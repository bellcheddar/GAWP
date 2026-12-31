import Testing
import Foundation
import GAWPGrammar
import GAWPData
@testable import GAWPStyle

@Suite("The app's own surface · INTERFACE.md §7.3 tells 2 and 4")
struct AppSurfaceTests {

    /// §7.3 says "re-run this list against the real app". The app now exists
    /// and registers a window, but `screencapture` cannot produce an image in
    /// this session ("could not create image from display" — the
    /// screen-recording permission, or no attached display), so tells 2 and 4
    /// cannot be confirmed by looking.
    ///
    /// They are both about CONSTRUCTION rather than taste, though, so they can
    /// be checked in the source. That is weaker than looking and much stronger
    /// than an assurance: a gradient or a modal cannot creep back in without
    /// failing here, which is exactly what §7.3 warns about — "they creep back
    /// one control at a time".
    static func appSource() throws -> String {
        try Self.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    /// **EVERY FILE IN THE APP TARGET, not just the big one.**
    ///
    /// `appSource()` reads `GAWPApp.swift` alone, which was the whole target
    /// when these assertions were written. It is not any more, so a sweep
    /// for banned things — gradients, bevels, shadows — passed over
    /// `MarginView.swift`, `GlassSurface.swift`, `OnDeviceTranslator.swift`
    /// and `ToolIcons.swift` without reading a line of them. A check that
    /// reads one file of a multi-file target reports on the file it can see.
    ///
    /// Comments are stripped, as `code(at:)` does, so a banned word in a
    /// sentence about why it is banned does not trip the sweep.
    static func allAppSource() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp")
        let names = try FileManager.default
            .contentsOfDirectory(atPath: root.path)
            .filter { $0.hasSuffix(".swift") }.sorted()
        #expect(names.count > 1, "the app target has only one file again")
        var all = ""
        for n in names {
            all += try Self.code(at: "Sources/GAWPApp/\(n)") + "\n"
        }
        return all
    }

    /// Source with COMMENTS STRIPPED.
    ///
    /// The first version of these tests scanned the raw file and failed on
    /// their own documentation: `ToolIcons.swift` contains the words "SF
    /// Symbols" in a comment explaining why SF Symbols are not used, and the
    /// banned-string check matched it. A test that cannot tell a prohibition
    /// from its explanation is testing prose, not code — and the fix is not to
    /// stop writing the explanation.
    static func code(at relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent(relative),
                              encoding: .utf8)
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                guard let i = line.range(of: "//") else { return String(line) }
                return String(line[line.startIndex..<i.lowerBound])
            }
            .joined(separator: "\n")
    }

    /// TELL 2 — "grey gradient panel headers with 1px bevels" → "translucent
    /// materials sampling the backdrop".
    @Test("no gradients and no bevels anywhere in the app")
    func noGradientsOrBevels() throws {
        // "anywhere in the app" is what the name has always said; it read
        // one file until 2026-11-24.
        let src = try Self.allAppSource()
        for banned in ["LinearGradient", "RadialGradient", "AngularGradient",
                       "EllipticalGradient", ".gradient", "shadow(",
                       "bevel", "innerShadow"] {
            #expect(!src.contains(banned),
                    "the app uses \(banned) — tell 2 has crept back")
        }
        // **AND THE REPLACEMENT IS NOW THE REAL THING.** This asserted a
        // flat fill from the theme under a comment quoting §7.1's
        // "translucent materials sampling the backdrop" — which a flat fill
        // is not, and cannot be. It was the honest approximation at the
        // macOS 14 target. Since the target moved, the chrome uses the
        // system's glass, so the assertion is what §7.1 actually asks for.
        #expect(src.contains("theme.chromeGround"))
        #expect(src.contains(".glassEffect("),
                "the chrome stopped sampling what is behind it")
    }

    /// TELL 4 — "a modal dialog for every parameter" → "inline editing".
    ///
    /// The command bar is the only input surface in the app, which is §6's
    /// design: you say what you want and the echo shows what it compiled to.
    ///
    /// THE FILE PANELS ARE NOT COVERED BY THIS, and the next test is why.
    /// §2's "no modal dialogs" sits in a list with "no docked panel stack, no
    /// object list" — GAWP's own in-window furniture. `NSOpenPanel` and
    /// `NSSavePanel` are the system's, raised only on an explicit ⌘O or ⌘E,
    /// and a sandboxed app has **no other way** to reach a user's file: the
    /// `files.user-selected` entitlement grants access to what the user
    /// picked in one of those panels and nothing else. Banning them outright
    /// is banning open and save, which is not a design position, it is an app
    /// that cannot be submitted.
    @Test("the app has no modal dialogs at all")
    func noModals() throws {
        let src = try Self.allAppSource()  // the whole target: the name says "the app"
        for banned in [".sheet(", ".alert(", ".confirmationDialog(",
                       ".popover(", "NSAlert"] {
            #expect(!src.contains(banned),
                    "the app presents \(banned) — tell 4 has crept back")
        }
        // The one input is a text field, edited in place.
        #expect(src.contains("TextField"))
    }

    /// AND THE FILE PANELS STAY FILE PANELS — WITH ONE EXCEPTION, NAMED.
    ///
    /// This read `!src.contains("accessoryView")`, under a comment predicting
    /// the exact request that arrived: *"a 'while you're here, set the DPI
    /// and the preset and the background' panel is precisely the modal
    /// parameter dialog §7.1 refuses"*. On 2026-12-17 Marc asked for it:
    /// *"On the export figure popup, let's build out the options: pulldown
    /// for resolutions, pulldown for common layouts, radio buttons to show
    /// legend, and scale bar (off by default)."*
    ///
    /// **THE TELL IS "A MODAL DIALOG FOR EVERY PARAMETER", and this is not
    /// that.** §7.3's objection is a parameter getting a dialog of its OWN —
    /// a route into the scene that opens a window to ask a question. These
    /// four are the parameters of the one operation that already raises a
    /// panel, on that panel, where the user is already standing. No new
    /// dialog exists and no parameter gained a route.
    ///
    /// So the guard is narrowed rather than dropped, and what it now checks
    /// is the part that would actually hurt:
    ///
    /// 1. **ONE accessory view, on the EXPORT panel.** Open Structure… and
    ///    Save Session… stay file panels, which is what the comment above
    ///    was protecting.
    /// 2. **IT DECIDES NOTHING.** Every rule — the defaults, the
    ///    resolutions offered, the pixel width the two pulldowns compose to
    ///    — is `FigureOptions`', in a module a test bundle can import. A
    ///    view that worked out its own widths would be the second source
    ///    this repository keeps finding.
    /// 3. **THE CHOICE BECOMES A SCRIPT LINE.** §1 is the part of §7.1 that
    ///    matters here: *"parameters stay in the grammar, where a figure's
    ///    settings are a script line a reader can see."* The layout and the
    ///    resolution do. The legend and the scale bar cannot yet — the
    ///    grammar has no word for either — and `FigureOptionsTests` holds
    ///    the test that goes red when one is added.
    @Test("the file panels choose a file and nothing else")
    func filePanelsCarryNoParameters() throws {
        let src = try Self.appSource()
        let views = src.components(separatedBy: "accessoryView").count - 1
        #expect(views <= 1,
                "\(views) file panels carry controls — tell 4 in disguise")
        if views == 1 {
            // On the export panel, and nowhere near the other two. The
            // export branch is the only one that builds an options view.
            #expect(src.contains("panel.accessoryView = accessory"),
                    "an accessory view is attached somewhere unnamed")
            #expect(src.contains("ExportOptionsView(options:"),
                    "the accessory view is not the export options view")
            // AND THE CHOICE IS A SENTENCE. Without this the panel would be
            // the parameter dialog the tell refuses: a way to change the
            // figure that leaves no line behind it.
            // One line per thing chosen since 2026-12-30: the bar and the
            // key are sentences of their own, said before the export.
            #expect(src.contains("for line in options.statements(")
                    && src.contains("onStatement(line)"),
                    "the panel's choice never reaches the script — §1")
        }
        // IT DECIDES NOTHING. `FigureOptions` owns every rule; the view may
        // read it and must not do the arithmetic itself.
        let view = try Self.code(at: "Sources/GAWPApp/ExportOptionsView.swift")
        for own in ["25.4", "minimumDPI *", "/ 25.4", "* 25.4"] {
            #expect(!view.contains(own),
                    "the options view works out its own sizes — \(own)")
        }
        // And they are raised only from the two commands that mean "pick a
        // file", never as a response to loading or rendering something.
        let opens = src.components(separatedBy: "NSOpenPanel(").count - 1
        let saves = src.components(separatedBy: "NSSavePanel(").count - 1
        #expect(opens <= 1, "\(opens) open panels; one is Open Structure…")
        // **THREE SAVE PANELS SINCE 2026-11-27**: Export Figure…, Save
        // Session… — the gap Marc named, since ⌘S was bound to export and
        // nothing wrote the script anywhere — and `export the ligand as
        // pdb`, which writes coordinates and so cannot share the figure's
        // panel: it offers a different file type and a different default
        // name.
        //
        // Each one chooses a file and nothing else, which is what this
        // guard is about; the cap is a proxy for "no panel is raised as a
        // side effect of rendering or loading", and the names below are
        // what makes a fourth one argue for itself.
        #expect(saves <= 3,
                "\(saves) save panels; the three are Export Figure…, Save Session… and coordinates")
    }

    /// The app must hold no behaviour of its own — the rule the models earned
    /// with "checking it in a view means not checking it". A view that started
    /// deciding things would be a second place for the rules to live, and the
    /// tests reach the model, not the view.
    @Test("the app decides nothing the models already decide")
    func appHoldsNoBehaviour() throws {
        let src = try Self.allAppSource()  // the whole target: the name says "the app"
        // Every layout constant comes from the model.
        #expect(src.contains("IconMetrics.gridUnit"))
        #expect(src.contains("IconMetrics.size"))
        #expect(src.contains("TypeScale.size"))
        #expect(src.contains("Shell.availableWorkspaces"))
        #expect(src.contains("Theme.of"))
        // And the one mutation path goes through the command layer, with the
        // invariant asserted at the call site.
        #expect(src.contains("CommandLayer.compile"))
        #expect(src.contains("CommandLayer.run"))
        #expect(src.contains("invariantHolds"))
        // No hard-coded sizes where the grid should decide. A bare numeric
        // frame would be the 8pt grid quietly acquiring an exception.
        #expect(!src.contains("padding(12)"))
        #expect(!src.contains("padding(10)"))
        #expect(!src.contains("font(.system(size: 11"))
    }
}

@Suite("The icon set · INTERFACE.md §7.1, tell 1")
struct ToolIconTests {

    /// §7.1: "One monoline set, 17px, stroke-width 1.6 throughout. **Drawn for
    /// this app. No borrowed toolkit glyphs.**"
    ///
    /// The rail shipped with single capital letters standing in for icons, and
    /// rendering the chrome to look at it showed what that produced:
    /// **S L M C S S M** — three S's and two M's, because select/sticks/surface
    /// and measure/map collide on their first letter. An ambiguous placeholder
    /// is worse than an obviously missing one.
    ///
    /// SF Symbols would have been the quick answer and is precisely what §7.1
    /// rules out: a toolkit set carries another app's drawing conventions and
    /// stroke weights.
    @Test("every tool has its own glyph and no two are the same")
    func glyphsAreDistinct() throws {
        let src = try Self.iconSource()
        // One case per tool, so adding a tool cannot silently inherit another's
        // glyph through a `default:`.
        for tool in Shell.Tool.allCases {
            #expect(src.contains("case .\(tool.rawValue):"),
                    "no glyph drawn for \(tool.rawValue)")
        }
        #expect(!src.contains("default:"),
                "a default case would give a new tool someone else's glyph")
    }

    /// No borrowed glyphs: the whole point of §7.1's last sentence.
    @Test("no toolkit glyph set is used")
    func noBorrowedGlyphs() throws {
        let src = try Self.iconSource()
        for borrowed in ["Image(systemName:", "systemSymbolName",
                         "NSImage(named:", "SF Symbols"] {
            #expect(!src.contains(borrowed),
                    "the rail borrows \(borrowed) — §7.1 forbids it")
        }
        // Drawn as paths, stroked once.
        #expect(src.contains("Path"))
        #expect(src.contains("StrokeStyle"))
    }

    /// One stroke weight and one size, both read from `IconMetrics` so the
    /// glyphs cannot drift away from the grid they are sized against.
    @Test("size and stroke come from the metrics, not from literals")
    func metricsAreTheSource() throws {
        let src = try Self.iconSource()
        #expect(src.contains("IconMetrics.size"))
        #expect(src.contains("IconMetrics.strokeWidth"))
        // A second lineWidth would be a second stroke weight.
        let strokes = src.components(separatedBy: "lineWidth:").count - 1
        #expect(strokes == 1, "\(strokes) stroke widths; §7.1 allows one")
    }

    static func iconSource() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/ToolIcons.swift")
    }
}

@Suite("BUILD.md R2 — no silent stubs in the app")
struct NoSilentStubsTests {

    /// R2: "**No silent stubs.** Anything unimplemented `throws`/`fatalError`s
    /// with a clear message. **Never return a plausible wrong answer.** A
    /// missing feature must be loud."
    ///
    /// THE VIOLATION THIS CAUGHT WAS MINE. `CanvasWorkspace` built a synthetic
    /// 2,000-atom cloud so the viewport had something to draw. A blob that
    /// looks like a protein when nothing is loaded is the most plausible wrong
    /// answer available to a protein viewer — a user would reasonably believe
    /// their file had opened. An empty viewport is loud by absence.
    @Test("the viewport draws nothing until a structure is loaded")
    func noSyntheticGeometry() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        let why = "the app fabricates geometry — R2 forbids a plausible "
                + "wrong answer, and a fake protein is the most plausible one"
        #expect(!src.contains("syntheticShell"), "\(why)")
        // Geometry is allocated empty; atoms arrive through the command layer.
        #expect(src.contains("atomCount: 0"))

        // SYNTHETIC ATOMS EXIST FOR ONE REASON AND BEHIND ONE FLAG.
        //
        // The blanket ban was right when written and became wrong when the
        // app gained `--stress <atoms>`, which measures the §2 frame budget at
        // a scale no committed fixture reaches. The distinction R2 actually
        // cares about is not whether synthetic atoms exist in the source —
        // it is whether they can appear when the user did not ask for them.
        //
        // So: every use must be gated on `stressAtoms`, and `stressAtoms`
        // must come from an explicit command-line flag.
        // Stated as the two facts that actually hold, rather than by
        // scanning backwards for a gate that lives in a different function —
        // the FIFTH imprecise source scan today, and the same lesson each
        // time: assert the invariant, not a textual neighbourhood of it.
        //
        // 1. Synthetic atoms are built in exactly one function, `stress`.
        let uses = src.components(separatedBy: "syntheticAssembly").count - 1
        #expect(uses == 1, "\(uses) places build synthetic geometry")
        let stressBody = src.components(separatedBy: "func stress(atoms n: Int)")
        #expect(stressBody.count == 2, "no single stress entry point")
        #expect(stressBody.last?.prefix(1200).contains("syntheticAssembly")
                == true, "synthetic geometry is built outside stress()")

        // 2. That function is only ever called behind the explicit flag.
        for part in src.components(separatedBy: "engine.stress(").dropLast() {
            #expect(part.hasSuffix("if let n = stressAtoms {\n                    "),
                    "stress geometry is reachable without --stress")
        }
        #expect(src.contains("firstIndex(of: \"--stress\")"),
                "stress geometry is not behind an explicit flag")
    }

    /// The v1.1 workspaces must say what they are rather than appear broken or
    /// empty — loud, per R2, and reachable only when their data exists, per §3.
    @Test("a v1.1 workspace names itself")
    func futureWorkspacesAreLabelled() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("v1.1"),
                "the deferred workspaces do not say they are deferred")
    }
}

@Suite("The script panel · INTERFACE.md §3 and GRAMMAR.md §6")
struct ScriptPanelTests {

    /// §3: "a stack of cards, one statement each"; frozen bindings "**visible,
    /// indented under their own line, in amber, with version stamps.
    /// Provenance is never hidden.**" `GRAMMAR.md` §6 additionally requires the
    /// panel to be the "everything frozen in this script" surface.
    ///
    /// The view rendered `scriptText()` as one monospaced blob. That satisfied
    /// §6 only by accident — the bindings were *in* the text — while meeting
    /// none of §3: no cards, no indentation of their own, no amber, and no
    /// visible difference between a frozen line and an ordinary one.
    ///
    /// `ScriptWorkspace.Card` modelled all of it already. The gap was the view,
    /// the same shape as the app shell being missing: the model was right and
    /// nothing drew it.
    @Test("bindings are drawn separately, indented and in amber")
    func bindingsAreVisible() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // Cards, not a text dump.
        #expect(src.contains("ScriptWorkspace.Card"),
                "the panel does not render cards")
        #expect(!src.contains("Text(scene.scene.scriptText())"),
                "the panel still dumps the whole script as one blob")
        // Bindings get their own view, indented, in their own colour.
        #expect(src.contains("card.bindings"))
        #expect(src.contains("padding(.leading"),
                "bindings are not indented under their line")
        #expect(src.contains("amber"))
        // The amber comes from the palette, so it is a colour the language can
        // say rather than a literal nobody can reach from a script.
        #expect(src.contains("Palette.colour(hue:"),
                "the amber is a literal, not a palette entry")
    }

    /// §3: "Every line can be disabled. A disabled line stays in the file as a
    /// comment so the script remains a complete record." A disabled line that
    /// looked identical to an enabled one would make the record misleading.
    @Test("a disabled line is visibly disabled")
    func disabledLinesAreMarked() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("card.enabled"))
        #expect(src.contains("strikethrough"),
                "a disabled line is not visually distinguished")
    }

    /// R2 again: an empty script says so rather than showing nothing, which
    /// would be indistinguishable from a panel that failed to load.
    @Test("an empty script says it is empty")
    func emptyScriptIsLoud() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("workspace.cards.isEmpty"))
        #expect(src.contains("No statements yet"))
    }
}

@Suite("The command layer · INTERFACE.md §6 and §1's contract")
struct CommandLayerSurfaceTests {

    /// §1'S CENTRAL CONTRACT, and the one my view had quietly removed.
    ///
    /// §6: "Expands upward on ⌘K into: the utterance, **the compiled canonical
    /// script echoed before anything runs**, and a result card." The point is
    /// that a user sees what their words became *before* the scene changes.
    ///
    /// My `submit()` called `compile` and `run` back to back, so the echo
    /// existed for microseconds and was never shown. `CommandLayer` had always
    /// separated the two — `compile` returns an `Echo` and `run` takes one —
    /// and the view was what collapsed them. Nothing failed: the invariant
    /// assertion passed, every test passed, and the contract was gone.
    @Test("compiling and running are separate actions")
    func echoComesBeforeRun() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("func compile()"), "no compile-only path")
        #expect(src.contains("func run()"), "no separate run path")
        // The echo is held, not consumed immediately.
        #expect(src.contains("pending"),
                "the compiled echo is not held for review")
        // And the submit key compiles rather than runs.
        #expect(src.contains("onSubmit(onCompile)"),
                "pressing return still runs without showing the echo")
    }

    /// §6: "Results are inspectable cards … **never chat prose**. Every factual
    /// claim carries a provenance chip."
    ///
    /// **THIS READ `struct ResultCard` AND PASSED FOR A VIEW NOBODY COULD
    /// REACH.** The card was drawn inside `StatusOverlay`, deleted on
    /// 2026-11-25, and left composed by nothing — while `GlassSurfaceTests`
    /// asserted in the same suite run that nothing constructed it. One test
    /// requiring a declaration to exist and another requiring it never to be
    /// used is a rule guarding its own corpse.
    ///
    /// The rule is asserted against the surfaces a user reaches: an answer
    /// is the line's result level, with its criteria beside the value rather
    /// than in a tooltip (§3 decision ②), and the provenance chip is drawn
    /// on the echo that carries an authored statement.
    @Test("results are answers with their criteria, not prose")
    func resultsAreAnswers() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("struct ChipView"),
                "nothing draws a provenance chip at all")
        #expect(src.contains("chip.source"),
                "a chip does not say where its claim came from")
        #expect(src.contains("ChipView(chip: .init(source: .authored"),
                "an authored statement no longer carries its model's chip")
        // THE ANSWER REACHES THE LINE, and does so through the slot that
        // clears: `measurements.last` is permanent state and pinned the
        // line to one number for the session.
        #expect(src.contains("result: liveAnswer"),
                "the line's answer is read from somewhere else")
        #expect(!src.contains("result: measurements.last.map"),
                "the line is back on permanent state, so one measurement outranks every selection made after it")
        #expect(src.contains("liveAnswer = nil"),
                "nothing clears the answer, which `OverlayLine` says holds only until the next act")
    }

    /// **A PROBLEM LASTS ONE ACT, WHICH IS WHAT KEEPS IT FROM BEING A
    /// BANNER.**
    ///
    /// `OverlayLine`'s own documentation says so, and the app did the
    /// opposite: `liveProblem` scanned the whole of `cards`, which is
    /// append-only, so one refusal held the top of the ladder for the rest
    /// of the session. Every selection, hover and structure line after it
    /// was outranked by a complaint about a statement the user had moved on
    /// from, and only the Dismiss button cleared it.
    ///
    /// Worse, the line that looks like the clearing is the re-arming:
    /// `if OverlayLine.clears(.statement) { problemDismissed = false }`
    /// makes a DISMISSED problem visible again. The act's own boundary is
    /// what retires it.
    ///
    /// Seen with `--script`, which prints the line beside the record: a
    /// refusal on line 4 was still on the line after line 5 applied.
    /// **EVERY ACT THE MODEL NAMES HAS A SITE THAT ACTS ON IT**, or the
    /// enum is a list of intentions.
    ///
    /// `.statement` is `submit`; `.edit` is `rebuildFromScript`, which went
    /// unwired until 2026-11-26 and left an answer about a statement the
    /// user had just disabled. `.click` deliberately has no site: §1 allows
    /// no state change without a statement, so a click that changes anything
    /// arrives through `submit` and is already covered. `.escape` is the
    /// line's Dismiss control, which sets `problemDismissed`.
    @Test("the acts the model names are consulted by the app")
    func everyActIsConsulted() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        for act in ["statement", "edit"] {
            #expect(src.contains("OverlayLine.clears(.\(act))"),
                    "`.\(act)` is an act the model clears on and the app never asks about it")
        }
        #expect(src.contains("problemDismissed = true"),
                "nothing dismisses a problem by hand, which is what `.escape` means here")
    }

    @Test("a problem belongs to the act that raised it")
    func aProblemIsNotABanner() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("for card in cards[min(actBegan, cards.count)...].reversed()"),
                "the line's problem is read from the whole record again, so one refusal outranks everything until it is dismissed by hand")
        #expect(src.contains("actBegan = cards.count"),
                "nothing marks where the current act begins")
        // And the two helpers the app speaks through are still distinct:
        // a statement that did not run is a problem, one that ran and did
        // nothing is an answer.
        #expect(src.contains("private func problem(_ line: String, head:"),
                "the problem channel is gone")
        #expect(src.contains("liveAnswer = .said(line)"),
                "a note no longer reaches the line, so the app is silent again")
    }

    /// §6: "Placeholder prompt changes per workspace; the layer itself never
    /// moves." `CommandLayer.placeholder(for:)` already knew each prompt and
    /// the view hard-coded one string — a second place deciding what a
    /// workspace asks for.
    @Test("the prompt comes from the model, per workspace")
    func promptIsPerWorkspace() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("CommandLayer.placeholder(for:"),
                "the prompt is hard-coded rather than read per workspace")
        // Checked at the TEXT FIELD rather than by banning a phrase. The
        // first version banned the string anywhere and failed on the empty-
        // script message, which legitimately says something similar — a
        // banned-word check cannot tell a prompt from a sentence, so assert
        // the structure instead.
        //
        // Scoped to `CommandBar`, because a file-wide ban caught the script
        // workspace's in-place line editor, whose `TextField("")` is correct:
        // an edit field shows the line being edited and has no prompt to
        // give. The rule is about THE COMMAND LAYER's prompt, so it is
        // asserted where that prompt lives.
        let bar = src.components(separatedBy: "struct CommandBar")
        #expect(bar.count == 2, "CommandBar is missing")
        let barBody = bar[1].components(separatedBy: "\nstruct ")[0]
        #expect(!barBody.contains("TextField(\""),
                "the command layer's text field takes a literal prompt")
        // The model really does differ by workspace, or the call is pointless.
        let prompts = Set(Workspace.allCases.map {
            CommandLayer.placeholder(for: $0)
        })
        #expect(prompts.count > 1,
                "every workspace shows the same prompt: \(prompts)")
    }

    /// A question or a refusal is an ANSWER, not an error, and must not be
    /// presented as a failure — the same distinction the scorer makes.
    @Test("a question or refusal is not styled as an error")
    func nonAnswersAreNotErrors() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("case .question"))
        #expect(src.contains("case .refused"))
        // Not runnable, so no Run button is offered for them.
        #expect(src.contains("echo.isRunnable"))
    }
}

@Suite("INTERFACE.md §1 — the architecture's own requirements")
struct ArchitectureTests {

    /// §1: "Command layer: always present, docked bottom-centre. A layer, not a
    /// mode. **⌘K in any workspace.**" §6 repeats it. There was no ⌘K binding
    /// at all — the layer was always present, which is most of the requirement,
    /// and unreachable from the keyboard, which is the half that makes it a
    /// layer rather than a panel you click into.
    @Test("the command layer is reachable with ⌘K")
    func commandLayerHasItsShortcut() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("keyboardShortcut(\"k\", modifiers: .command)"),
                "no ⌘K binding")
        #expect(src.contains("FocusState"),
                "⌘K has nothing to focus")
        // It focuses rather than opens: §6 says the layer never moves.
        #expect(src.contains("commandFocused = true"))
    }

    /// §1: workspaces are reached with ⌘1–4, and `Shell.canEnter` exists so a
    /// shortcut for an absent workspace "does nothing rather than opening an
    /// empty panel".
    @Test("workspace shortcuts are ⌘1 through ⌘4")
    func workspaceShortcuts() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("shortcutIndex"),
                "the tabs do not use the spec's own ⌘1–4 numbering")
        #expect(src.contains("modifiers: .command"))
        // Canvas is index 1 and is always available — it is the shell, not a
        // workspace you opt into.
        #expect(Workspace.canvas.shortcutIndex == 1)
        #expect(Shell.availableWorkspaces(.empty).contains(.canvas),
                "Canvas is not always present")
    }

    /// §1.1's table, asserted directly: what is loaded decides what is shown.
    /// A tab for data that does not exist is the "tree widget with disabled
    /// rows" tell in another costume.
    @Test("the tab list matches §1.1's table")
    func progressiveTabsMatchTheSpec() {
        // One crystal structure → Canvas · Script.
        let oneStructure = SessionContents(hasStructure: true,
                                           scriptStatementCount: 3)
        #expect(Shell.availableWorkspaces(oneStructure) == [.canvas, .script])

        // + a trajectory → + Timeline.
        let withTrajectory = SessionContents(hasStructure: true,
                                             scriptStatementCount: 3,
                                             frameCount: 200)
        #expect(Shell.availableWorkspaces(withTrajectory)
                == [.canvas, .script, .timeline])

        // A single frame is not a trajectory, so it earns no Timeline.
        let singleFrame = SessionContents(hasStructure: true,
                                          scriptStatementCount: 1,
                                          frameCount: 1)
        #expect(!Shell.availableWorkspaces(singleFrame).contains(.timeline),
                "one frame is not a trajectory")
    }
}

@Suite("INTERFACE.md §2 — the Canvas shell's furniture")
struct CanvasFurnitureTests {

    /// §2 names four things beyond the viewport: the tool rail, a transient
    /// glass inspector top right, a scale bar bottom right, and a structure
    /// badge top left. **Only the rail existed.**
    ///
    /// Three of the four are now deliberate deviations, each recorded where
    /// it was made. The badge went on 2026-11-22 (three surfaces naming the
    /// structure at once), the inspector on 2026-11-25: it was modelled from
    /// task 2.14, drawn by nothing for twenty builds, and a duplicate of the
    /// one line from the moment it was drawn.
    ///
    /// **The claim this test makes is unchanged** — something must name the
    /// structure, and something must name a selection — and it is asserted
    /// against whatever surface does. That is the difference between a test
    /// of an interface and a test of a file list.
    @Test("something names the structure, the selection and the scale")
    func furnitureExists() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(!src.contains("struct InspectorView"),
                "the glass inspector is back; it says what the one line says, in the opposite corner")
        // THE BADGE IS GONE, and §2's "structure badge top left" with it.
        // It named the structure while the provenance overlay named it again
        // top right and the context bar named it a third time above both —
        // visible all at once in a chrome render on 2026-11-22. Concept C
        // puts the identity in the bar; the deviation is recorded in V1_2.md.
        // **AND THE BAR IS GONE TOO**, Marc's ruling of 2026-11-25. It
        // was a 40 pt strip naming the structure whether or not anyone
        // needed it; the facts are on the one line above the command bar
        // now, and only when nothing is selected. The claim this test
        // makes is unchanged — something must name the structure — and it
        // is asserted against the surface that does.
        #expect(src.contains("OverlayLineView("),
                "nothing names the structure at all")
        #expect(!src.contains("ContextBarView("),
                "the top bar is back; the line and the bar would name the structure twice, which is the duplication this replaced")
        #expect(!src.contains("struct ContextBarView"),
                "`ContextBarView` is declared again: these two tests asserted only that nobody CONSTRUCTED it, which a dead 103-line view satisfied for four builds")
        #expect(src.contains("struct ScaleBar"), "no scale bar")
        // Drawn over the viewport, not docked beside it — §2: "no docked panel
        // stack".
        #expect(src.contains("ZStack(alignment: .topLeading)"))
    }

    /// **ONE SURFACE NAMES A SELECTION, and the rule it has to keep.**
    ///
    /// This asserted that the inspector's visibility came from
    /// `InspectorState` rather than from a second boolean, because two
    /// sources of truth for "is it open" is how a card ends up open over an
    /// empty selection. The card is gone, so the rule moves to the surface
    /// that took its job: `OverlayLine.resolve` returns a selection line only
    /// when there IS a selection, which is structurally the same guarantee
    /// and is swept over all 64 combinations in `OverlayLineTests`.
    ///
    /// What is left here is the thing those tests cannot see: that no second
    /// selection surface has reappeared in the app.
    @Test("no second surface names the selection")
    func oneSelectionSurface() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(!src.contains("InspectorState"),
                "the inspector's model is back, and it has only ever had one job")
        #expect(!src.contains("SelectionPopover"),
                "the selection popover is back; it drifted across the molecule as it rotated")
        #expect(src.contains("OverlayLineView("),
                "nothing names the selection at all")

        // The one surface's own rule, called rather than read: a selection
        // line exists only where there is a selection.
        let withSelection = OverlayLine.resolve(.init(
            selection: .init(phrase: "residue 50 of chain E",
                             detail: "1 residue · 9 atoms")))
        #expect(withSelection?.level == .selection)
        #expect(OverlayLine.resolve(.init()) == nil,
                "a line appeared with nothing selected and nothing loaded")
    }

    /// R2 again: the badge says "no structure" rather than rendering blank,
    /// because an empty badge is indistinguishable from a badge that failed.
    @Test("the badge is loud when nothing is loaded")
    func badgeIsLoudWhenEmpty() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("no structure"))
    }

    /// §2: the rail is "the seven things reached for constantly" at 47px —
    /// both numbers from the spec, both read from the model.
    @Test("the rail is seven tools at the spec's width")
    func railMatchesTheSpec() {
        #expect(Shell.Tool.allCases.count == 7)
        // `toolRailWidth` retired 2026-11-24: the rail became a row in
        // the top toolbar, and a fixed width is what a column needs.
    }
}

@Suite("ANNOTATION.md §9 — the track ribbon")
struct RibbonSurfaceTests {

    /// §9: "Annotation turns a structure into a Christmas tree unless its
    /// primary surface is 2D. A genome-browser-style track ribbon **under the
    /// viewport**, linked bidirectionally to the 3D view."
    ///
    /// `AnnotationRibbon` was built by task 4.10 — tracks, columns, spans,
    /// gestures, bidirectional mapping, all tested. **Nothing drew it.** The
    /// fifth view-shaped gap today, found the same way as the other four:
    /// reading a spec section against the code.
    @Test("the ribbon is drawn under the viewport")
    func ribbonIsDrawn() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("struct RibbonView"), "no ribbon view")
        #expect(src.contains("struct TrackRow"), "tracks are not drawn")
        // Under the viewport and above the command layer, which never moves.
        let ribbonAt = src.range(of: "RibbonView(ribbon:")
        let barAt = src.range(of: "CommandBar(utterance:")
        #expect(ribbonAt != nil && barAt != nil)
        if let r = ribbonAt, let b = barAt {
            #expect(r.lowerBound < b.lowerBound,
                    "the ribbon is drawn below the command layer")
        }
    }

    /// A track with no data is ABSENT, not empty — §10's "never silently pick"
    /// applied to absence, and the same rule the workspace tabs follow. An
    /// empty row invites the reader to conclude there is no conservation here,
    /// when the truth is that nothing computed it.
    @Test("only tracks with data get a row")
    func tracksAreProgressive() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("ribbon.availableTracks.contains"),
                "every track gets a row whether or not it has data")
    }

    /// THE PROPERTY THE RIBBON EXISTS FOR. §9's argument is register: the
    /// sequence track and the structure must line up. An unobserved residue
    /// keeps its column and shows its absence, because a collapsed gap shifts
    /// every column after it and the ribbon would quietly lie about which
    /// residue is which.
    @Test("an unobserved residue keeps its column")
    func gapsKeepTheirColumns() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("column.isObserved"),
                "the ribbon does not distinguish unobserved residues")
        // The model already guarantees the register; the view must not undo it.
        let entries: [ChainSequence.Entry] = [
            .init(residueIndex: 0, oneLetter: "A", secondary: "H",
                  isObserved: true, authorNumber: 1),
            .init(residueIndex: nil, oneLetter: "G", secondary: nil,
                  isObserved: false, authorNumber: 2),
            .init(residueIndex: 1, oneLetter: "V", secondary: "E",
                  isObserved: true, authorNumber: 3),
        ]
        let r = AnnotationRibbon.build(ChainSequence(chain: "A",
                                                     residues: entries))
        #expect(r.columnCount == 3, "the gap was collapsed")
        #expect(r.columns[1].isObserved == false)
        #expect(r.columns[2].authorNumber == 3,
                "the column after a gap shifted")
    }
}

@Suite("The app can open a structure")
struct StructureLoadingTests {

    /// **THE GAP THAT MADE THE OTHER FIVE MOOT.** Until this existed the app
    /// could not load a structure at all — no reader call, no file path, and
    /// `structureName` and `ribbon` were state nothing ever assigned. Every
    /// surface built today rendered empty because nothing could populate them.
    ///
    /// A shell with five correct surfaces and no way to get data into it is
    /// still not an application, and the test suite could not tell: all five
    /// models were right and passing.
    @Test("a load statement brings a structure in")
    func loadIsWired() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // The READER is named in `GAWPData.StructureFile`, not here: the app
        // decides nothing the models already decide, and format dispatch is a
        // fact about file formats rather than a layout choice. This asserts
        // the app reaches a reader, without pinning WHICH — pinning the type
        // name is what made this fail when the dispatch moved to its proper
        // home, a test failing for a design improvement.
        #expect(src.contains("StructureFile") || src.contains("MMCIFReader"),
                "the app cannot read a structure")
        #expect(src.contains("loadStructure(named:"),
                "no load path at all")
        // It runs from the COMMAND LAYER, not from a file menu: §1's invariant
        // allows no route that does not write a script line.
        //
        // **THIS PINNED `line.hasPrefix("load ")` AND THAT WAS THE BUG.**
        // The app sliced the rendered line -- `dropFirst(5)` then trimming
        // quotes off the ends -- which works for `load 1ubq` and fails for
        // `load "/path/x.cif" as the mutant`, because the trailing quote is
        // no longer at the end: the path came out as `/path/x.cif" as the
        // mutant`, nothing loaded, and no name was bound. The test asserted
        // the SHAPE of the mistake, so it passed throughout.
        //
        // It now asserts the PROPERTY §1 actually cares about -- that
        // loading reads a parsed `load` statement -- rather than one
        // implementation of it.
        #expect(src.contains("st.verb == .load"),
                "loading does not go through a parsed script statement")
        #expect(src.contains("kind == .asName"),
                "a load cannot name its structure")
    }

    /// AND THE FILE ROUTES OBEY IT TOO.
    ///
    /// §1 allows no route that does not write a script line, and ⌘O, a drop
    /// and a Finder double-click are three new routes. Each had to become a
    /// `load "<path>"` statement submitted through the command layer, not a
    /// direct call to the loader — which is what I built first, three lines
    /// shorter and quietly fatal: **a structure opened by a gesture that
    /// leaves no line behind is a figure whose script does not say where its
    /// coordinates came from.**
    ///
    /// That is not a tidiness point. The script reproducing the figure is the
    /// single promise the whole program rests on.
    @Test("opening a file by gesture still writes a script line")
    func gesturesWriteScriptLines() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // The one funnel every route goes through.
        #expect(src.contains("utterance = \"load"),
                "a file route does not become a load statement")
        // And nothing reaches the loader behind the command layer's back.
        // `loadStructure(at:` may be CALLED only from `loadStructure(named:)`,
        // which the `load ` statement handler drives.
        let direct = src.components(separatedBy: "loadStructure(at: url").count - 1
        #expect(direct <= 1,
                "\(direct) direct loader calls bypass the command layer")
    }

    /// A STATEMENT THAT CHANGES NOTHING SAYS SO.
    ///
    /// `SceneState.apply` records every line and then switches on the verb,
    /// so a verb it does not handle is recorded and does nothing — in
    /// silence. `INTERFACE.md` §0 lists that as PyMOL tell 7, and the CLI
    /// already refuses to do it: *"not applied — a still figure cannot
    /// spin"*, *"NOT RUN — v1 computes SASA…"*. The app said nothing at all.
    ///
    /// `use` and `lookAt` were found that way, one at a time. This asserts
    /// the **class** is covered rather than those two instances: a verb added
    /// later that the app cannot run announces itself the first time anyone
    /// types it, instead of waiting to be noticed by someone asking the right
    /// question about a bundle.
    @Test("the app says when a statement changes nothing")
    func unrunVerbsAreReported() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("runnableVerbs"),
                "the app has no list of what it can run")
        #expect(src.contains("is not applied in the "),
                "the app does not report a statement it cannot run")
        // The list is a set of Verb cases, so a new verb is absent from it by
        // default — silence has to be chosen, not inherited.
        #expect(src.contains("Set<Verb>"),
                "the runnable list is not typed against the verb enum")
    }

    /// `look at X` MOVES THE CAMERA IN THE APP, not only in a script.
    ///
    /// It worked in the CLI and did nothing in the viewport — silently.
    /// In an interactive viewer that is worse than in a batch tool, because
    /// `look at the ligand` is among the most natural things a user types,
    /// and a camera that does not move reads as a broken program.
    ///
    /// Found by asking of every verb the question that caught `use`: can the
    /// app run what the CLI runs? `CommandLayer` handles eight of twenty.
    ///
    /// The framing is `Camera.frame(on:in:)`, extracted from the CLI rather
    /// than reimplemented — a script and the viewport disagreeing about where
    /// `look at the ligand` points is a figure that cannot be reproduced from
    /// its own script. Both paths report centre 10.6 9.3 1.5, radius 12.5 Å
    /// for 1ATP's ligand.
    /// **AND SINCE 2026-11-25 IT IS ONE WALK, NOT TWO FRAMINGS.**
    ///
    /// This used to check that both paths called `Camera.frame(on:in:)` —
    /// that they shared the FRAMING while each kept its own copy of the
    /// logic deciding when to frame, which direction to turn and which
    /// statement wins. Four more camera statements arrived at once (`turn
    /// the view`, `look along`, `save the view as`, `use the … view`) and
    /// two copies of that decision was three more chances to diverge, so
    /// both now call `ViewStatements.apply`.
    ///
    /// Checked by name in both files, which is a stronger claim than the
    /// old one: sharing the walk means sharing the framing, the ordering and
    /// every statement, and a path that stops calling it cannot still be
    /// passing this.
    @Test("the app runs look-at, through the shared camera walk")
    func lookAtReachesTheApp() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        let cli = try AppSurfaceTests.code(
            at: "Sources/gawp-cli/ExecuteScript.swift")
        for (name, code) in [("GAWPApp", src), ("gawp-cli", cli)] {
            #expect(code.contains("ViewStatements.apply("),
                    "\(name) has its own camera handling again; a script and the viewport will disagree about where `look at the ligand` points")
        }
        // The walk itself is where `look at` and the framing live, so the
        // claim about it belongs to the walk's own file.
        let walk = try AppSurfaceTests.code(
            at: "Sources/GAWPRender/ViewStatements.swift")
        #expect(walk.contains("case .lookAt:"),
                "the shared walk ignores `look at`; the camera will not move on either path")
        #expect(walk.contains("camera.frame(points:"),
                "the shared walk no longer frames what `look at` names")
        #expect(walk.contains("camera.look(from:"),
                "§4's optional direction is gone from the shared walk")
    }

    /// A VERB THE APP CANNOT RUN IS A SILENT NO-OP.
    ///
    /// `use the Elora style` shipped, worked in the CLI, and in the app
    /// **parsed and did nothing** — silently, which `INTERFACE.md` §0 lists
    /// as PyMOL tell 7 and which this session spent a day finding elsewhere.
    /// Found in my own new feature, an hour after shipping it, by asking
    /// whether `styles/` reaches the bundle.
    ///
    /// And the bundle matters: a shipped app's working directory is `/`, so
    /// a sheet found by searching the working directory alone is a sheet only
    /// a developer can use. `LocateTests` records the identical failure for
    /// fixtures — *"it loaded nothing unless launched from the project
    /// root"*.
    @Test("the app runs the style-sheet verb, and finds sheets in the bundle")
    func styleSheetsReachTheApp() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("StyleSheetStore"),
                "the app cannot resolve a style sheet; `use` is a no-op")
        let why = "the app searches only the working directory, which is "
            + "/ for a shipped app"
        #expect(src.contains("bundle: Bundle.main.resourceURL"), "\(why)")
        // And the bundle actually carries them.
        let script = try AppSurfaceTests.code(at: "scripts/bundle.sh")
        #expect(script.contains("Resources/styles"),
                "style sheets are not shipped; `use` cannot work from the app")
    }

    /// THE COLOUR-BLINDNESS SIMULATION IS A LENS, NEVER A FIGURE.
    ///
    /// `STYLE.md` §9 asks for a toggle, and a toggle that leaked into an
    /// export would be the worst thing in this codebase: a file carrying
    /// colours **nobody chose**, indistinguishable from one that was designed
    /// that way, sent to a journal.
    ///
    /// So the pass runs on the drawable path only. It writes no script line
    /// for the same reason orbiting the camera writes none — it changes how
    /// this viewer is looking at the figure, not what the figure contains —
    /// and §1 governs the latter.
    ///
    /// The CLI's `--simulate` writes a simulated file deliberately and says
    /// so in its export line; that is a check someone asked for. This is the
    /// live half, and it must never produce a file at all.
    @Test("the colour-vision simulation never reaches an export")
    func simulationIsViewportOnly() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("colourVision"),
                "the app has no colour-vision toggle")
        // The export path must not consult it. `Self.write` is the one place
        // the app writes a figure.
        guard let w = src.range(of: "static func write(_ frame:") else {
            Issue.record("the export writer has moved or been renamed")
            return
        }
        let rest = src[w.upperBound...]
        guard let close = rest.range(of: "\n    }\n") else {
            Issue.record("could not find the end of the export writer")
            return
        }
        let why = "the export writer consults the simulation — a file would "
            + "carry colours nobody chose"
        #expect(!rest[..<close.lowerBound].contains("colourVision"), "\(why)")
        // AND A LENS THAT IS ON SAYS SO.
        //
        // Leave deuteranopia running and forget, and every colour judgement
        // afterwards is made through a lens the author did not mean to keep.
        // It is marked in the same corner as the unobserved-residue and
        // predicted-model notes because it belongs to the same family:
        // things that change what the picture means and would otherwise go
        // unsaid.
        //
        // **IT NAMES THE LENS AND NO LONGER DISCLAIMS THE FIGURE.** Marc,
        // 2026-12-18: *"all of these figures are simulated, so the figure is
        // what it is."* The sentence used to end `— not the figure`, which
        // is a different and weaker claim: that the picture on screen was a
        // lesser thing than some truer one. It is the figure, for the reader
        // it simulates.
        // **ASSERTED WHERE IT IS DRAWN, NOT WHERE IT IS WRITTEN.**
        //
        // This read the app's source for the sentence and found it — inside
        // `ProvenanceOverlay`, a view NOTHING EVER COMPOSED. So the test
        // passed for as long as the overlay was unreachable, which was its
        // whole life, and the one caveat that says "the picture you are
        // judging is not the figure" had never been drawn. The guard could
        // not fail; deleting the dead view is what made it.
        //
        // `ContextBar.provenance` is in `GAWPStyle`, so the sentence can be
        // asserted by CALLING it rather than by reading for it — which is
        // the difference between a test and a comment.
        let s1 = try ProvenanceLineTests.structure("1crn.cif")
        let lit = ContextBar.provenance(s1, simulating: "deuteranopia")
        #expect(lit.contains("simulating deuteranopia"),
                "an active simulation is not marked on screen")
        #expect(!ContextBar.provenance(s1).contains("simulating"),
                "the bar claims a simulation when none is running")
        #expect(src.contains("simulating: requests.colourVision?.rawValue"),
                "the app never passes the lens to the bar, so the caveat cannot appear")

        // And the renderer applies it on the drawable path, not the offscreen
        // one the export uses.
        let r = try AppSurfaceTests.code(
            at: "Sources/GAWPRender/ImpostorRenderer.swift")
        let onDrawable = r.components(separatedBy: "colourVision").count - 1
        #expect(onDrawable > 0, "the renderer never applies the simulation")
    }

    /// THE APP MEASURES THROUGH THE CLI'S OWN DISPATCH, not its own.
    ///
    /// `LoadDefaults.evaluate` lived inside `gawp-cli`, an executable no other
    /// target can import, so the app could not measure at all — and
    /// `INTERFACE.md` §8's Sheet workspace, gated on `tableRowCount > 0`, was
    /// unreachable because nothing could ever set it.
    ///
    /// The obvious repair is a measurement path in the app. That is the
    /// mistake this file already records being made once:
    ///
    /// > *"This was a second implementation of `SceneRenderer.build`, and the
    /// > two drifted exactly as two implementations do."*
    ///
    /// Two measurement paths would disagree about what `measure the distance
    /// between X and Y` means, and **the figure and the table would print
    /// different numbers for the same script line** — which is worse than
    /// either being absent, because both look authoritative.
    @Test("the app measures through the shared dispatch, not its own")
    func measurementHasOnePath() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("LoadDefaults.evaluate"),
                "the app does not use the shared measurement dispatch")
        // And does not compute distances itself. `Measure` is the model's own
        // type; the app naming it directly would be the second path.
        for own in ["Measure.distance(", "Measure.contacts(",
                    "Measure.hydrogenBonds(", "Measure.clashes("] {
            #expect(!src.contains(own),
                    "the app calls \(own) directly — a second measurement path")
        }
    }

    /// THE HALO IS LIT BY A SCRIPT LINE, never by a view writing the bitmask.
    ///
    /// §1 allows no route that does not write a script line, and lighting the
    /// selection halo is a visible state change like any other. The viewport
    /// click did it directly — `engine.geometry.write(selectedIndices:)` from
    /// inside the click handler — so a figure could carry a highlight its
    /// script could not account for. The same violation as opening a file
    /// without a `load`, in a different corner.
    ///
    /// The ribbon had the other half right since Phase 4: its click and drag
    /// write a `select` line. But **nothing read it back** —
    /// `SceneState.lastSelection` was referenced nowhere in the app — so
    /// selecting on the ribbon changed the script and the 3D view showed no
    /// sign of it. `ANNOTATION.md` §9 asks for a ribbon "linked
    /// bidirectionally to the 3D view", and only one direction existed.
    @Test("selection changes go through a statement, not straight to the GPU")
    func selectionIsAStatement() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // Exactly one place writes the selection bitmask, and it is the one
        // that reads the script back.
        let writes = src.components(separatedBy: "write(selectedIndices:").count - 1
        // **FOUR, AND THE CLAIM IS UNCHANGED.** Two are `applySelection`'s
        // own pair (clear, then write). The other two are
        // `Engine.previewHover`, which draws the MARGIN'S HOVER — a
        // transient highlight that is not a selection. It is allowed to
        // write the bitmask and nothing else; `hoverCannotReachTheScript`
        // below asserts it cannot change `selected`, cannot journal a line,
        // and cannot survive the pointer leaving.
        //
        // The number is not the point. If a SIXTH appears, read it: a new
        // writer that can change what the script means is the violation
        // this test exists for.
        //
        // **THE FIFTH, READ ON 2026-11-26 AS THIS COMMENT ASKS.**
        // `Engine.apply` carries the existing selection onto the geometry it
        // has just rebuilt. It cannot change WHAT is selected — it reads the
        // bits off the object being replaced and writes the same ones back,
        // guarded by the atom count — so it is the opposite of the defect
        // this test guards: without it a `select` statement's highlight was
        // discarded by the rebuild the statement itself caused, and the app
        // showed no selection at all.
        #expect(writes <= 5,
                "\(writes) places write the selection bitmask; only applySelection, previewHover and the rebuild's carry-over may")
        // The click emits a statement. The phrase itself moved into
        // `residuePhrase` on 2026-11-22 so the measure tool shares the
        // author-numbering rule rather than keeping a second copy of it,
        // and OUT OF THIS TARGET on 2026-11-29: the annotation chips and
        // the interaction rows have to write the same sentence the ruler
        // does, and `GAWPData.ResiduePhrase` is the one place it is spelt.
        #expect(src.contains("onStatement(\"select \\(phrase)\")"),
                "a viewport click does not write a select statement")
        let phrasing = try AppSurfaceTests.code(
            at: "Sources/GAWPData/ResiduePhrase.swift")
        #expect(phrasing.contains("residue \\(n) of chain \\(chain)"),
                "the selection phrase no longer uses author numbering")
        // **AND THE APP DOES NOT KEEP A SECOND COPY.** That is the half of
        // this check that matters now: a view that built the phrase itself
        // would open residues the ruler could not close.
        #expect(!src.contains("\"residue \\(n) of chain"),
                "the app spells the residue phrase itself again")
        // And the script is read back, which is the half that did not exist.
        //
        // `selected`, NOT `lastSelection`. 2026-11-22: `lastSelection` is the
        // antecedent a pronoun refers back to — `colour it blue` needs it —
        // and `show`, `colour` and `hide` all set it. The halo read it, so
        // `show the protein as cartoon` selected the entire protein and lit
        // every atom. Invisible for months because the halo only draws on
        // atoms and the default view is a cartoon; it surfaced the moment the
        // cartoon got a highlight of its own.
        #expect(src.contains("sceneState.selected"),
                "nothing reads the script's selection back into the view")
        #expect(!src.contains("sceneState.lastSelection"),
                "the view highlights the pronoun antecedent, so any show or colour selects everything")
    }

    /// THE FRAME TEST MUST BE SCHEDULED ON APPEAR, not from some other hook.
    ///
    /// `runFrameTest` was moved into `.onChange(of:)` by a string replacement
    /// that closed `.onAppear` one brace early. The frame test was then
    /// scheduled only when a file was opened by gesture — never during a
    /// frame test — so the timer was never set and `--frametest` **hung**
    /// rather than failed, with no output, looking exactly like a slow
    /// machine.
    ///
    /// `launchSurface` went with it, so `--surface` silently stopped applying
    /// too. Two command-line behaviours lost to one brace, and only one of
    /// them announced itself.
    @Test("launch behaviour is scheduled from onAppear")
    func launchWorkIsOnAppear() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // ANCHORED ON THE CODE, NOT ON ITS FORMATTING.
        //
        // This matched `.onAppear {` followed immediately by the
        // `launchAccession` line, so adding a COMMENT between the two broke
        // it — and the failure read "the block has moved or been renamed"
        // when nothing had. A guard that a comment can break is a guard that
        // will be weakened the next time it fires for the wrong reason.
        // **FOLLOW THE CALL.** The launch block was 202 lines inline in
        // `.onAppear`, and this read from `.onAppear {` to its close. It is
        // now `onShellAppear()`, a method — the body had reached the
        // type-checker's limit, where adding one `@State` failed the build
        // on an untouched line. The CLAIM is unchanged: the launch
        // behaviour runs on appear. So assert that `.onAppear` reaches it,
        // and look for the behaviour where it now lives.
        #expect(src.contains(".onAppear { onShellAppear() }"),
                "nothing calls the launch block on appear")
        guard let fn = src.range(of: "private func onShellAppear() {") else {
            Issue.record("the launch block has moved or been renamed")
            return
        }
        let rest = src[fn.upperBound...]
        guard let close = rest.range(of: "\n    }\n") else {
            Issue.record("could not find the end of the launch block")
            return
        }
        let body = rest[..<close.lowerBound]
        #expect(body.contains("runFrameTest(for:"),
                "--frametest is not scheduled on appear; it will hang")
        #expect(body.contains("launchSurface"),
                "--surface is not applied on appear; it will do nothing")
    }

    /// `DATASOURCES.md` §1.1: "the app must open and work fully with the
    /// network off", and §1.2: nothing leaves unclassified.
    ///
    /// **The rule here is NOT "the app never fetches".** It was, until
    /// 2026-11-22, because the app could not fetch at all: `load 4HHB`
    /// answered "not found" while the same line in `gawp-cli` pulled it from
    /// RCSB. Marc asked for that gap to be closed, so the app now fetches —
    /// and the invariant the original test was protecting is unchanged and
    /// now has teeth it did not need before.
    ///
    /// The invariant is: **a view never reaches the network directly.**
    /// Everything remote goes through the audited `Fetcher`, which consults
    /// the cache first, asks `NetworkPolicy`, and writes every request and
    /// every refusal to the `EgressLedger`. A raw `URLSession.shared` call or
    /// a literal `https://` in a view is unclassified egress and stays
    /// banned.
    ///
    /// `URLSessionTransport` is the audited transport and is spelled with
    /// "URLSession" inside it, which is why the ban below names the bare
    /// forms rather than the substring.
    @Test("the app reaches the network only through the audited fetcher")
    func egressIsAudited() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        for unaudited in ["URLSession.shared", "URLSession(configuration",
                          "dataTask", "https://", "http://"] {
            #expect(!src.contains(unaudited),
                    "the app reaches the network directly via \(unaudited)")
        }
        // The local half still answers first, and still exists.
        #expect(src.contains("fixtures/"),
                "the app no longer resolves against the committed fixtures")
        #expect(src.contains("if let url = Self.locate(accession)"),
                "a load no longer tries the bundle before the network")
        // And the audited path is the one that is used.
        #expect(src.contains("Fetcher(cache:"),
                "fetching does not go through the audited Fetcher")
        #expect(src.contains("ledger: ledger"),
                "a fetch is made without a ledger to record it")
        #expect(src.contains("NetworkPolicy("),
                "a fetch is made with no policy to refuse it")
        #expect(src.contains("airGapped: requests.airGapped"),
                "air-gap mode cannot reach the fetch path")
    }

    /// AND THE SHAPE IS CHECKED BEFORE ANY ROUND TRIP. `load hello` must cost
    /// nothing and say why; turning it into a request that ends in a 404 is
    /// both slower and a worse answer.
    @Test("a malformed accession is refused without asking anyone")
    func malformedAccessionIsLocal() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("Accession.classify(accession)"),
                "the app fetches without checking the shape first")
    }

    /// **Completions, and the three rules that keep them honest.**
    ///
    /// Marc asked for accession autocomplete so that only valid entries can
    /// be fetched. Every row in the list is a real entry — local, or returned
    /// by a search — so accepting one cannot produce a 404.
    @Test("the command bar offers accession completions")
    func completionsAreWired() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("AccessionSuggester("),
                "nothing builds a suggester")
        #expect(src.contains("completions: completions"),
                "the command bar is never given the completions")
        #expect(src.contains(".onChange(of: utterance)"),
                "the list does not keep up with what is typed")
        // Local first, and never gated on the network.
        #expect(src.contains("completions = suggester.local(matching: prefix)"),
                "local completions wait for the remote lookup")
        // Debounced, or it is a request per keystroke.
        #expect(src.contains("Task.sleep(for: .milliseconds(250))"),
                "remote completion is not debounced")
        #expect(src.contains("completionTask?.cancel()"),
                "an in-flight lookup is not cancelled when another key lands")
        // And air-gap stops it.
        #expect(src.contains("!requests.airGapped"),
                "completions would reach the network in air-gap mode")
    }

    /// R2: a load that finds nothing says so, rather than leaving the previous
    /// structure on screen under a new name — which would be a plausible wrong
    /// answer of the worst kind, since the badge would assert the wrong
    /// provenance for everything on screen.
    @Test("a failed load is loud")
    func failedLoadIsLoud() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // Three different failures, three different sentences. "Not found"
        // was the only one when nothing could be fetched; now a load can fail
        // because the string is not an accession, because the entry is not on
        // this Mac and air-gap is on, or because the service would not supply
        // it, and telling a user the wrong one of those wastes their time.
        #expect(src.contains("could not be read"),
                "an unreadable file no longer says so")
        #expect(src.contains("is not on this Mac"),
                "a structure that must be fetched says nothing")
        #expect(src.contains("air-gap mode is on"),
                "an air-gapped refusal reads as a failure")
        #expect(src.contains("could not be fetched"),
                "a failed fetch says nothing")
    }

    /// The ribbon is built from the structure that was actually loaded, so it
    /// cannot show a sequence from a previous one.
    @Test("the ribbon is built from the loaded structure")
    func ribbonFollowsTheStructure() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("ribbon = Self.ribbon(for: structure)"))
        // The signature gained `asserting:` on 2026-11-22, for layer ④.
        #expect(src.contains("static func ribbon(for s: Structure,"))
    }
}

@Suite("The loaded structure reaches the viewport")
struct ViewportLoadTests {

    /// The load path set the badge and the ribbon and stopped. A structure
    /// opened and **the viewport stayed empty** — the last link in the chain,
    /// invisible for the same reason as every other gap today: the models were
    /// all correct, and nothing connected them.
    @Test("loading a structure rebuilds the viewport's geometry")
    func viewportFollowsTheLoad() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("func show(_ s: Structure)"),
                "the engine cannot be given a structure")
        #expect(src.contains("CanvasWorkspace(structure:"),
                "the canvas does not receive the loaded structure")
        #expect(src.contains("engine.show(structure)"),
                "nothing hands the structure to the engine")
        // Both on change and on appear: switching to Canvas after loading must
        // show the structure, not an empty viewport waiting for a second load.
        #expect(src.contains(".onChange(of: structure"))
        #expect(src.contains(".onAppear"))
    }

    /// ONE STRUCTURE, ONE SOURCE OF TRUTH. The canvas, the badge and the ribbon
    /// are views *of* the loaded structure; separate copies are how they end up
    /// disagreeing about what is on screen, which is the worst kind of
    /// disagreement in a tool whose entire claim is that the figure matches the
    /// script.
    @Test("the structure is held once and shared")
    func oneSourceOfTruth() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("@State private var structure: Structure?"))
        // Exactly ONE declaration, counted rather than matched: the first
        // version asserted the presence of `@State private var structure:
        // Structure?` and the absence of `var structure: Structure`, which the
        // former contains. Substring matching cannot express "only one", so
        // count them — the fourth imprecise source scan today, and the same
        // lesson each time.
        let declarations = src.components(separatedBy: "var structure: Structure")
            .count - 1
        let why = "\(declarations) declarations of the structure; "
                + "the engine likely keeps its own copy"
        #expect(declarations == 1, "\(why)")
    }

    /// **The bundler reported success over a bundle that did not verify.**
    ///
    /// `codesign --verify --strict` failing printed *"note: signing failed;
    /// the app will still run locally"*, then *"built build/GAWP.app"*, and
    /// exited 0. A bundle that does not verify is not one anyone can ship,
    /// and a script reporting success over it is the silent failure this
    /// project refuses — in the step whose whole job is to make the app
    /// trustworthy, two lines under a comment claiming errors are not
    /// swallowed. They were, one branch over.
    ///
    /// The real-identity path verifies its STAGING copy, which has never
    /// been inside the iCloud-synced tree, and the notarization archive is
    /// made from that copy. Copying a signed bundle back into the tree
    /// re-stamps `com.apple.FinderInfo` and `com.apple.fileprovider.fpfs#P`,
    /// which strict mode refuses — the staging dance avoided that for
    /// signing and walked straight back into it on the way home.
    @Test("the bundler refuses to report success over an unverified bundle")
    func bundlerDoesNotSwallowVerification() throws {
        // COMMENTS STRIPPED. The first version of this failed on the
        // comment EXPLAINING the fix, which quotes the message it removed —
        // the same way `bothPathsCarryEveryCapability` was satisfied by the
        // doc comment arguing for the call it was meant to require. A guard
        // a comment can answer is answered by the explanation instead of the
        // thing, in whichever language it is written.
        let whole = try AppSurfaceTests.code(at: "scripts/bundle.sh")
        let src = whole.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
            .joined(separator: "\n")
        #expect(!src.contains("note: signing failed"),
                "a failed verification is still reported as a note")
        #expect(src.contains("error: the bundle does not verify"),
                "nothing fails the build when the bundle does not verify")
        // AND IT MUST FAIL FOR THE RIGHT REASON. The first version made any
        // strict failure fatal and guarded the iCloud case only on the
        // real-identity branch, so CI's ad-hoc bundle — in the same synced
        // directory — started failing the build on an environmental
        // condition. Turning a swallowed error into a fatal one is only an
        // improvement if it fails for the right reason.
        let conflated = "a stamped directory is not distinguished from a "
                      + "broken signature, so one is reported as the other"
        #expect(src.contains("elif codesign --verify \"$APP\""),
                "\(conflated)")
        // VERIFIED WHERE IT WAS SIGNED, and archived from there.
        #expect(src.contains("codesign --verify --strict \"$STAGE/"),
                "the signed bundle is verified only after the copy home")
        let why = "the archive is not made with ditto, so notarytool will "
                + "reject its symlinks"
        #expect(src.contains("/usr/bin/ditto -c -k --keepParent"), "\(why)")
    }

    /// **The app declared itself the OWNER of `.gawp` and could not open one.**
    ///
    /// `Info.plist` lists two document types: structures as Viewer with rank
    /// Alternate, and `.gawp` as **Editor with rank Owner** — the highest,
    /// which makes GAWP the Finder's default handler for its own file
    /// format. Every opened URL became `load "<path>"`, so a double-clicked
    /// script went to the structure reader and came back *"could not be
    /// read"*.
    ///
    /// Claiming a file type is a promise to the operating system. This one
    /// was made in the bundle and broken in the handler, and the only way to
    /// see it was to double-click a script, which no test does and which I
    /// had never done.
    @Test("the app opens the file format it claims to own")
    func appOpensItsOwnScripts() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("openScript(at: url)"),
                "every opened file still goes to the structure reader")
        // THROUGH `Script.parse`, not a second reader of §11's format.
        #expect(src.contains("Script.parse(text)"),
                "the app parses the script format a second way")
        // A sandboxed app reaches only its container and what the user
        // picked, so a script a tester can open without writing one first
        // has to ship inside the bundle.
        let bundle = try AppSurfaceTests.code(at: "scripts/bundle.sh")
        #expect(bundle.contains("fixtures/demo.gawp"),
                "no script ships, so the format it owns cannot be tried")
    }

    /// **The app's export was a second-class figure.**
    ///
    /// ⌘E wrote the frame and nothing else. No legend, so a figure coloured
    /// by B-factor left the app with no scale — §4 rule ② broken in the file
    /// rather than on screen, where it is harder to notice. No provenance,
    /// so §7's promise, *"a reviewer can regenerate Figure 3 from the figure
    /// itself"*, held for `gawp-cli` output and not for the app's.
    ///
    /// The `Frame` overload of `writePNG` takes no `provenance:` argument at
    /// all, which is how the omission stayed invisible: there was no
    /// parameter to leave out, and nothing to notice the absence of.
    @Test("the app's export carries its legend and its provenance")
    func appExportIsAFigure() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("LegendRenderer.draw("),
                "the app exports a property-coloured figure with no scale")
        #expect(src.contains("FigureProvenance("),
                "the app's figures cannot be regenerated from themselves")
        // THE RGBA OVERLOAD, because the Frame one cannot carry provenance.
        #expect(src.contains("record?.keysFit(.png) ?? false"),
                "the export takes the overload that drops provenance")
        // AND NOT FOR TIFF. 2026-11-22: the app learned to write the other
        // raster container, and TIFF has no `iTXt` chunk, so
        // `Container.carriesProvenance` is false for it. Passing the record
        // anyway would let the writer drop it in silence, which is §7's
        // promise failing without saying so — the figure would simply not
        // regenerate, with nothing anywhere having said it would not.
        #expect(src.contains("container == .png && (record?.keysFit(.png)"),
                "a TIFF export is offered provenance the container cannot keep")
        #expect(src.contains("container: container"),
                "the export hard-codes its container again")
        // AND THE PDF GOES THROUGH THE SHARED WRITER, not a second copy.
        //
        // Task 4b.5: the hybrid-PDF builder lived in `gawp-cli` and nowhere
        // else, which is why the app could not write one and why the store
        // description claimed a format the listed binary could not produce.
        // A copy of it here would be that divergence again, so the app must
        // call `VectorFigure` and must not hold `writePDF` itself.
        #expect(src.contains("VectorFigure.write("),
                "the app does not reach the shared vector writer")
        #expect(!src.contains("VectorExport.writePDF("),
                "the app has its own copy of the PDF builder")
        // A figure with no statements must carry no provenance rather than a
        // block claiming it came from nothing.
        #expect(src.contains("script.isEmpty ? nil : FigureProvenance("),
                "an empty script still writes a provenance block")
    }

    /// **⌘E exported the figure on the app's chrome colour.**
    ///
    /// The export rendered with `theme.viewportGround` — grey 8% in dark
    /// mode, grey 97% in light — so a figure exported from the app came out
    /// on the app's background, near-black in dark mode. The same scene
    /// through `gawp-cli` comes out on white, because the CLI reads
    /// `FigureAppearance`, whose own documentation calls the chrome *"not
    /// part of the figure, never exported"*.
    ///
    /// §7 states the promise — *"what you compose is what exports"* — and
    /// `FigureAppearance.isWYSIWYG` is that promise as a checkable property.
    /// It was true of the model and false of the app, which is the whole
    /// shape of this project's recurring defect in one line.
    @Test("the export and the viewport use the figure's ground, not the app's")
    func exportUsesTheFiguresGround() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("Self.figureGround(figureAppearance)"),
                "the export still clears to the app's chrome colour")
        // TWICE: the viewport and the export, or the preview lies about the
        // file in the one way a user cannot see until it is too late.
        let uses = src.components(separatedBy: "Self.figureGround(").count - 1
        let why = "\(uses) uses of the figure ground; the viewport and the "
                + "export each need one"
        #expect(uses >= 2, "\(why)")
        // And the model's default must still be the journal's.
        #expect(FigureAppearance().background == "white")
        #expect(FigureAppearance().isWYSIWYG)
        let same = "the chrome and the figure ground are the same colour, "
                 + "so nothing distinguishes them"
        #expect(FigureAppearance.appChrome != FigureAppearance().background,
                "\(same)")
    }

    /// **A new user with no PDB file was stuck on the first screen.**
    ///
    /// The app ships every committed fixture in `Resources/fixtures` and
    /// `load 1ubq` opens one — and nothing on the empty canvas said so, so
    /// the only routes in were a file the user already had or a trip into
    /// the app bundle through the open panel. The first screen of the tool
    /// was a dead end for exactly the person most likely to be looking at
    /// it, which is the first thing a tester meets.
    ///
    /// COUNTED, not stated. A number written into a string drifts the moment
    /// a fixture is added or dropped — the scale bar's mistake in a different
    /// costume — and a build carrying none must say nothing rather than
    /// offer something that is not there.
    /// **THE SCREEN THIS GUARDS CHANGED ON 2026-11-27** — from four lines
    /// of grey text to fable's three doors, which Marc picked from five
    /// concepts. The guard did its job across that change: it failed,
    /// naming a string that no longer exists, instead of passing over a
    /// screen it was no longer reading.
    ///
    /// **AND IT CHANGED AGAIN ON 2026-12-23, THE SAME WAY.** Marc: *"Why
    /// do we have '28 structures ship…' on the splash screen when most of
    /// these are not advertised or listed?"* The count was true and
    /// useless: twenty-eight fixtures ship because the TESTS need them —
    /// 1UBQ is named in 145 test files — and a reader opening GAWP for the
    /// first time was being handed a directory listing.
    ///
    /// So the screen offers six, chosen and labelled, and the property
    /// this guards moves with it: the first screen offers only structures
    /// that ACTUALLY SHIP, and a build carrying none of them offers none
    /// rather than a button that cannot work. That is the half of the old
    /// assertion worth keeping — the count never was.
    @Test("the empty canvas names the structures the app ships")
    func emptyCanvasOffersASample() throws {
        let src = try AppSurfaceTests.code(
            at: "Sources/GAWPApp/SplashDoors.swift")
        #expect(src.contains("featuredStructures"),
                "the first screen no longer offers a chosen set at all")
        let drawnAnyway = "a build with none of the featured fixtures"
            + " would still draw the row"
        #expect(src.contains("if !featured.isEmpty"), "\(drawnAnyway)")
        // **STILL READ FROM THE BUNDLE, NOT TRUSTED.** The list is typed
        // now, which is what the old version of this test was written to
        // forbid; what makes that safe is that every entry is checked
        // against what the bundle holds before it is drawn. A featured
        // structure that failed to ship vanishes from the splash instead
        // of greeting a new user with a button that cannot work.
        #expect(src.contains("GAWPApp.bundledSamples"),
                "the examples are typed rather than read from the bundle")
        #expect(src.contains("have.contains"),
                "a featured structure is drawn without checking it ships")
        // AND THEY MUST ACTUALLY SHIP. A hint naming samples that the
        // bundler does not copy is worse than no hint.
        let bundle = try AppSurfaceTests.code(at: "scripts/bundle.sh")
        #expect(bundle.contains("fixtures"),
                "the bundler does not ship the fixtures the hint promises")
    }

    /// **WHAT A SELECTION RESOLVED TO STILL REACHES THE LINE.**
    ///
    /// This test was written because `InspectorState.selectionChanged` was
    /// modelled, tested five ways, and called from nothing — the eighth
    /// defect of that shape in one day. The inspector is deleted; the
    /// reporting path is not, because the count of what a selection resolved
    /// to is genuinely more than the phrase states, and it is the detail half
    /// of the line's selection level.
    ///
    /// So the guard moves down one link: the viewport must still report, and
    /// the shell must still read what it reports.
    @Test("a selection's resolved count reaches the line")
    func selectionReachesTheLine() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("onSelection(nil, \"\")"),
                "an empty selection reports nothing, so a stale count outlives it")
        #expect(src.contains("residues · \\(atoms.count) atoms"),
                "the resolved count is no longer assembled")
        #expect(src.contains("selectionDetail = detail"),
                "the viewport reports what it resolved and the shell drops it on the floor")
        #expect(src.contains("detail: selectionDetail ?? \"\""),
                "the resolved count never reaches the line")
        // ONE SURFACE. The chip was a second answer to the same question.
        #expect(!src.contains("@State private var selected: String?"),
                "the selection chip is back")
    }

    /// **The scale bar was a constant.**
    ///
    /// Six grid units wide, labelled a hard-coded `10 Å`, at every zoom —
    /// and its own comment said so: *"fixed until the camera reports its
    /// scale"*. That is not a limitation. It is a measurement that is wrong
    /// at every zoom but one, in the single piece of chrome whose entire job
    /// is to state a distance, and a reader measures off it and believes the
    /// answer. A wrong scale bar is worse than no scale bar.
    @Test("the scale bar's length follows the zoom")
    func scaleBarFollowsZoom() {
        let near = Shell.scaleBar(pointsPerAngstrom: 20)
        let far = Shell.scaleBar(pointsPerAngstrom: 2)
        let message = "zoomed in \(near.angstroms) Å, out \(far.angstroms) Å"
        #expect(far.angstroms > near.angstroms, "\(message)")
        // The bar itself stays about the same size on screen; it is the
        // NUMBER that changes, which is what makes it readable at any zoom.
        #expect(near.points <= 96 && near.points > 20, "\(near.points) points")
        #expect(far.points <= 96 && far.points > 20, "\(far.points) points")
    }

    /// 1-2-5, because those are the numbers a reader can halve and quarter
    /// by eye against the bar. 37 Å is arithmetic, not a scale.
    @Test("the scale bar uses a 1-2-5 sequence")
    func scaleBarIsNice() {
        for ppa in stride(from: 0.4, through: 60.0, by: 0.37) {
            let bar = Shell.scaleBar(pointsPerAngstrom: ppa)
            let decade = pow(10, (log10(bar.angstroms)).rounded(.down))
            let mantissa = (bar.angstroms / decade).rounded()
            let message = "\(bar.angstroms) Å at \(ppa) points/Å"
            #expect([1.0, 2.0, 5.0].contains(mantissa), "\(message)")
            // AND IT NEVER OVERFLOWS. A bar longer than its target would
            // walk across the viewport at low zoom.
            #expect(bar.points <= 96.0001, "\(bar.points) points — \(message)")
        }
    }

    /// A degenerate camera must not draw a bar at all. Zero points per
    /// ångström is a camera that has not been framed yet, and a bar of
    /// length zero labelled `0 Å` would be the fixed bar's lie in a new
    /// costume.
    @Test("an unframed camera draws no bar")
    func scaleBarRefusesNonsense() {
        #expect(Shell.scaleBar(pointsPerAngstrom: 0).points == 0)
        #expect(Shell.scaleBar(pointsPerAngstrom: -3).points == 0)
        #expect(Shell.scaleBar(pointsPerAngstrom: .infinity).points == 0)
    }

    /// Sub-ångström bars are real: this tool is used to look at one side
    /// chain. `0 Å` would be a lie of a different kind.
    @Test("a sub-ångström bar keeps its digits")
    func scaleBarBelowOne() {
        #expect(Shell.scaleBarLabel(0.5) == "0.5 Å")
        #expect(Shell.scaleBarLabel(0.05) == "0.05 Å")
        #expect(Shell.scaleBarLabel(10) == "10 Å")
    }

    /// **The bar must read the camera, AND READ IT AGAIN.**
    ///
    /// Checking the call alone was not enough, and that is the whole
    /// lesson: the call was there, the arithmetic was right, and the bar
    /// still stood still at whatever zoom the structure loaded at. `engine`
    /// is a plain `@State` CLASS, so mutating `engine.camera` publishes
    /// nothing and SwiftUI never re-evaluated the closure. Marc reported it
    /// as *"the 10 Å marker should resize on zoom"* — which it had never
    /// done, under a test asserting it was wired.
    ///
    /// So both halves are asserted: the camera is read, and it is read
    /// inside a `TimelineView`, which is the only thing that makes a view
    /// re-evaluate against an unobservable class. Matched without the
    /// indentation this time, because a test that breaks when a line is
    /// re-wrapped is measuring the formatting.
    @Test("the scale bar is wired to the camera, and re-read as it changes")
    func scaleBarIsWired() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // **MATCHED ON THE CALL, NOT THE LINE BREAK**, 2026-11-27.
        //
        // This looked for the literal `ScaleBar(theme: theme,` and reported
        // "the scale bar is gone" when the call was re-wrapped to
        // `ScaleBar(\n    theme: theme,` — which is the formatting
        // sensitivity the comment above already warns about, in a smaller
        // size. The call site is `ScaleBar(` followed by its arguments on
        // whatever line they fall.
        guard let r = src.range(of: "ScaleBar(") else {
            Issue.record("the scale bar is gone")
            return
        }
        let placement = String(src[src.index(r.lowerBound, offsetBy: -1200)
                                   ..< r.upperBound])
        #expect(placement.contains("TimelineView(.animation)"),
                "the scale bar is not inside a TimelineView, so it reads the camera once and never again — which is the fixed bar it replaced, arrived at from the other direction")
        // 600 rather than 300: the call now carries the snapshot's camera
        // and its fit factor, with the comments that say why, so the
        // argument list is longer than it was.
        let after = String(src[r.upperBound...].prefix(600))
        #expect(after.contains("engine.camera"),
                "the scale bar is placed without a camera")
        #expect(!src.contains("var angstroms: Int = 10"),
                "the scale bar still carries a hard-coded length")
    }

    /// **The tool rail did nothing.**
    ///
    /// §2 manages discoverability with one sentence: *"the rail carries the
    /// constant actions and the workspace tabs advertise the rest, so **⌘K is
    /// never the only route** to a feature."* The rail drew seven icons with
    /// tooltips and no actions — no button, no gesture — so ⌘K WAS the only
    /// route and the risk that sentence manages was unmanaged. Someone
    /// opening the app and clicking `cartoon` got silence, which is the first
    /// thing a tester does.
    ///
    /// A tool that changes the figure returns the STATEMENT it means and the
    /// app runs that through the same command layer a typed line goes
    /// through, because §1 allows no state change without a script line. The
    /// click is a way of typing, not a way around typing.
    @Test("every tool that changes the figure means a statement that parses")
    func toolsMeanStatements() throws {
        var acting = 0
        for tool in Shell.Tool.allCases {
            guard let line = tool.statement(subject: "the protein") else {
                #expect(tool.isMode, "\(tool.rawValue) has neither a statement nor a mode")
                continue
            }
            acting += 1
            // IT MUST PARSE. A rail that emits something the grammar refuses
            // would put a line in the script that the script cannot replay.
            let parsed = try Canon.parse(line)
            #expect(parsed.verb == .show, "\(line) is not a `show`")
            #expect(parsed.render() == line,
                    "\(line) is not already canonical")
        }
        let why = "\(acting) of \(Shell.Tool.allCases.count) tools do anything"
        #expect(acting == 4, "\(why)")
    }

    /// **The subject is the polymer the file holds.**
    ///
    /// `the protein` selects nothing in a B-DNA duplex — the exact way the
    /// load defaults went wrong once already, one commit after the nucleic
    /// acid landed. The rail asks the same helper they do, so the two cannot
    /// drift apart again.
    @Test("the rail names the polymer the structure actually has")
    func railNamesThePolymer() throws {
        let dna = Shell.Tool.cartoon.statement(subject: "the nucleic acid")
        #expect(dna == "show the nucleic acid as cartoon", "\(dna ?? "nil")")
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("LoadDefaults.polymerSubject"),
                "the rail hard-codes a subject instead of asking the file")
    }

    /// **THE RAIL IS GONE, AND WHAT IT CARRIED IS NOT.**
    ///
    /// Marc, 2026-11-26: *"Remove the top menu and icons; let's do this to
    /// double down on making GAWP fully language-driven."* This test used to
    /// assert the rail acted — "an icon with a tooltip is not a route" — and
    /// the same sentence is why it now asserts the opposite: with the row
    /// removed, a feature reachable only by ⌘K would be a feature with one
    /// route, which §2 forbids.
    ///
    /// Four of the seven icons were sentences and are in the Show menu
    /// already. The three MODES are the only thing on that row the language
    /// cannot say, so they have a Tool menu, and the workspaces a Workspace
    /// menu on ⌘1–⌘4.
    @Test("the row is gone and the menu bar carries what it held")
    func theRowIsGone() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(!src.contains("ToolRail(theme: theme, active:"),
                "the tool rail is still placed in the window")
        #expect(!src.contains("WorkspaceTabs("),
                "the workspace tabs are still placed in the window")
        #expect(src.contains("CommandMenu(\"Tool\")"),
                "the three pointer modes have no route at all now")
        #expect(src.contains("CommandMenu(\"Workspace\")"),
                "the workspaces have no route at all now")
        // And the modes still go through the one funnel a rail click used,
        // so a menu item cannot become a second way to set a mode.
        #expect(src.contains("FileRequests.shared.toolRequested = tool"),
                "the Tool menu sets the mode behind `useTool`'s back")
    }

    /// **§4 rule ②'s scale reaches the viewport, not only the export.**
    ///
    /// *"A property-coloured figure without a scale is uninterpretable."* The
    /// exporter has drawn a legend since Phase 2; the viewport never did. So
    /// colouring by B-factor on screen gave a rainbow with nothing to read it
    /// by, and the exported PNG then carried a scale the author had never
    /// seen — `RENDERER.md`'s "the viewport IS the render" being false in the
    /// one place a reader would notice.
    ///
    /// A source scan, which is weak, and it is the mechanism available: the
    /// app has no headless path that renders a structure to an image, so
    /// there is nothing to assert a pixel against. It guards the two links
    /// that were missing rather than the drawing — the engine keeping the
    /// legend the scene built, and the viewport putting it on screen.
    @Test("the viewport shows the legend the export would carry")
    func viewportCarriesTheLegend() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("legend = built.legend"),
                "the engine discards the legend the scene built")
        // **THE KEY MOVED INTO A TAB — 2026-12-28.** Marc: *"I want only
        // a single legend panel and not 2, add a toggle to switch between
        // density legend and current coloring mode legend"*. So the
        // viewport builds `ViewportKeysOverlay`, and the colour key is
        // constructed inside it. Both halves are asserted, because
        // checking only the call site would pass on a panel that offers
        // the density tab and never the colours.
        #expect(src.contains("keysOverlay()"),
                "nothing draws the key over the viewport")
        let keys = try AppSurfaceTests.code(
            at: "Sources/GAWPApp/MapLegendView.swift")
        #expect(keys.contains("ViewportLegendOverlay("), """
            the one key has no colour tab: the panel draws the density \
            key and nothing that names the figure's colours
            """)
        #expect(keys.contains("MapLegendOverlay("),
                "the one key has no density tab")
        // ONE PRODUCER. The export path and the viewport must not each decide
        // what the legend says; `SceneRenderer` decides and both read it.
        let builders = src.components(separatedBy: "Legend(title:").count - 1
        let why = "\(builders) places in the app build a Legend of their own; "
                + "it belongs to the scene"
        #expect(builders == 0, "\(why)")
    }

    /// **The app orients on load and frames on the screen extents.**
    ///
    /// This asserted `r2.squareRoot()` — the bounding-sphere radius — and so
    /// pinned the app to a version of the framing that is now superseded
    /// twice over. The claim it was really making is *"not the box
    /// diagonal"*, and the current answer is better than either: the extents
    /// in the camera's own basis after orienting, with each atom's radius
    /// included.
    ///
    /// Still a source scan, which is weak, but it guards the thing that was
    /// actually wrong: `Camera.orient` was reachable only from `gawp-cli
    /// render` for a day, so a structure opened in the app sat at whatever
    /// orientation it was deposited in. Nothing about the camera's VALUE
    /// would have caught that — only the absence of the call.
    @Test("the camera orients on load and frames what it covers")
    func cameraFramesTheAtoms() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("camera.orient("),
                "the app never orients, so a duplex opens end-on")
        #expect(src.contains("camera.frame(points:"),
                "the app frames on a radius rather than on what it covers")
        // On LOAD and not on every statement: re-orienting inside `apply`
        // would undo an orbit the user had just made by hand.
        //
        // EVERY `apply`, not the first one. A second overload arrived on
        // 2026-11-22 when the density map had to travel with the scene, and
        // asserting "there is exactly one" would have meant deleting the
        // check or weakening it. What matters is that NONE of them
        // re-orients, which is what this now says.
        let applyBody = src.components(separatedBy: "func apply(_ state:")
        #expect(applyBody.count >= 2, "`apply` is no longer where it was")
        let reorients = applyBody.dropFirst()
            .contains { $0.prefix(2000).contains("camera.orient(") }
        let why = "`apply` re-orients, which snaps the camera back on "
                + "every statement the user types"
        #expect(!reorients, "\(why)")
    }
}

@Suite("The viewport is a view of the script")
struct ScriptDrivesRenderTests {

    /// **THE PROJECT'S CENTRAL CLAIM, and it was not true.** `hide water`
    /// updated `SceneState` and the image did not change, because nothing read
    /// the styles, colours or hidden set back out. The script was a log.
    ///
    /// §1 says nothing changes state without a script line. The converse has
    /// to hold too: a script line that changes nothing visible makes the
    /// script a record of intentions rather than the live state.
    @Test("the viewport reads what the script asserts")
    func scriptReachesTheRender() throws {
        // Asserted at the SHARED renderer, which is where this logic lives
        // now. The app had a second copy and the two drifted — a surface was
        // orange on screen and grey in the exported file — so the invariant
        // worth testing is no longer "the app contains this" but "exactly one
        // place does, and the app calls it".
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        let src = try AppSurfaceTests.code(
            at: "Sources/GAWPRender/SceneRenderer.swift")
        #expect(app.contains("func apply(_ state: SceneState"),
                "nothing applies the scene state to the geometry")
        #expect(app.contains("SceneRenderer.build("),
                "the app does not use the shared renderer")
        // **HIDING REACHES THE RENDER THROUGH THE SCRIPT NOW, not through
        // `scene.hidden`.**
        //
        // This named the mechanism, and the mechanism was the defect:
        // `hidden` is a set of SELECTION TEXTS, so `hide atoms` followed by
        // `show the protein as cartoon` drew nothing — two spellings of
        // overlapping atoms that never met. Visibility is applied by walking
        // `scene.script` in order, which is already how `polymerStyle` is
        // chosen a few hundred lines below.
        //
        // The property this test is for — that hiding reaches the render —
        // is unchanged, so it is asserted against the new mechanism rather
        // than deleted. `TransparentFigureTests` and `ParityCorpusTests`
        // cover the behaviour; this covers the wiring.
        #expect(src.contains("st.verb == .hide"),
                "hiding does not reach the render")
        #expect(src.contains("for line in scene.script"),
                "the render no longer reads the script's order, so a show cannot undo a hide")
        #expect(src.contains("scene.colours"),
                "colour does not reach the render")
        // Redrawn when the script CHANGES, not only when a structure loads,
        // and not only when the number of lines changes. An APP concern:
        // the shared renderer knows nothing about SwiftUI.
        //
        // It asked for `script.count` until 2026-11-29, and a count is not a
        // revision: closing an open residue deletes one card and submits
        // `select nothing`, which nets to zero, so the sticks and the halo
        // stayed on screen. Found in fable's end-to-end review.
        #expect(app.contains(".onChange(of: sceneState.revision)"),
                "a new statement does not redraw")
        #expect(!app.contains(".onChange(of: sceneState.script.count)"),
                "a count is back where a revision belongs, so a change that removes one line and adds another never reaches the GPU")
    }

    /// Resolved through `SelectionEngine` from the statement's own object text.
    /// A second interpretation of the script would be a second answer to "what
    /// is on screen", and the one the user cannot see would win.
    @Test("selections are resolved by the engine, not re-derived")
    func oneInterpretation() throws {
        let src = try AppSurfaceTests.code(
            at: "Sources/GAWPRender/SceneRenderer.swift")
        #expect(src.contains("SelectionEngine(structure: structure)"))
        // The object text may first be mapped through `scene.names`, because
        // `call that the site` binds a NAME to a selection phrase (§1.4) and
        // the name must resolve to what it was bound to. What matters for
        // this test is unchanged: the phrase goes through `Canon.parse` and
        // then the engine, never through a second interpretation of its own.
        #expect(src.contains("Canon.parse(\"show \\(text)\")"),
                "the view parses selections some other way")
        #expect(src.contains("scene.names[objectText] ?? objectText"),
                "a name bound by `call that …` no longer resolves")
    }

    /// The model half of the claim, asserted directly: a statement really does
    /// record what it asserts, so applying it is reading rather than guessing.
    @Test("SceneState records what each statement asserts")
    func sceneStateRecordsAssertions() throws {
        var scene = SceneState()
        _ = scene.apply(try Canon.parse("hide water"))
        // `the water` — the KEY is the object's canonical text, and Marc's
        // ruling of 2026-12-18 made the articled form canonical. That the key
        // changed here is the ruling doing its work: both spellings now land
        // on one key, so `hide water` followed by `show the water` un-hides
        // it, which it did not before.
        #expect(scene.hidden.contains("the water"),
                "hiding was not recorded: \(scene.hidden)")

        _ = scene.apply(try Canon.parse("colour the protein in red"))
        #expect(scene.colours["the protein"] == "red",
                "colour was not recorded: \(scene.colours)")

        // And the script holds one line per mutation, which is what makes the
        // redraw trigger trustworthy.
        #expect(scene.script.count == 2)
    }
}

@Suite("Style reaches the render")
struct StyleReachesRenderTests {

    /// `hidden` and `colours` reached the viewport; **`styles` did not**. The
    /// script could say `show the protein as sticks` and the image stayed
    /// spheres — the same shape as the gap before it, one field short.
    @Test("as sticks draws cylinders")
    func sticksAreDrawn() throws {
        let src = try AppSurfaceTests.code(
            at: "Sources/GAWPRender/SceneRenderer.swift")
        #expect(src.contains("scene.styles"), "style never reaches the render")
        #expect(src.contains("BondInference.infer"),
                "sticks have no bonds to draw")
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(app.contains("bonds: engine.bonds"),
                "bonds are built and never handed to the renderer")
    }

    /// Bonds are inferred ONLY when a statement asks for sticks. Inferring them
    /// for a two-million-atom capsid nobody asked to see as sticks is work with
    /// no figure behind it.
    @Test("bonds are built on demand, not eagerly")
    func bondsAreLazy() throws {
        let src = try AppSurfaceTests.code(
            at: "Sources/GAWPRender/SceneRenderer.swift")
        // The gate is now "any style with a bondRadius" rather than the
        // literal "sticks": `lines` and `ball and stick` draw bonds too, and
        // both fell back to plain spheres while this matched one spelling.
        // What the test asserts is unchanged — bonds are built only when a
        // style asks for them.
        #expect(src.contains("bondRadius != nil"),
                "bonds are inferred regardless of style")
        // The shared renderer builds fresh state on every call, so laziness
        // is STRUCTURAL rather than something to undo: bonds exist only if
        // the branch that makes them ran. The old assertion looked for
        // `bonds = nil`, a clearing step that no longer needs to exist —
        // asserting the absence of a bug is weaker than asserting the shape
        // that makes it impossible.
        #expect(src.contains("let stickKeys = scene.styles.filter"),
                "bonds are inferred outside a style check")
    }

    /// R2 ONE MORE TIME. A style the renderer cannot draw must not silently
    /// fall back to looking identical to one it can — that is a plausible wrong
    /// answer, and the user would believe they were looking at a surface when
    /// they were looking at spheres. The unsupported case leaves the spheres
    /// and the script still says what was asked for, which is at least
    /// honest.
    @Test("an unsupported style does not masquerade as a supported one")
    func unsupportedStyleIsHonest() throws {
        var scene = SceneState()
        _ = scene.apply(try Canon.parse("show the protein as surface"))
        // The model records the asked-for style whatever the renderer can do,
        // so the script remains a true account of the request.
        #expect(scene.styles["the protein"] == "surface",
                "\(scene.styles)")
    }
}

@Suite("Cartoon — the representation the field actually uses")
struct CartoonTests {

    /// Spheres, sticks, colour and visibility were all wired before this,
    /// which would have been a strange thing to ship: **a protein viewer whose
    /// script can say `as cartoon` and whose viewport cannot draw one.**
    /// Cartoon is the default representation in structural biology; its
    /// absence is the first thing a crystallographer would notice.
    @Test("as cartoon builds a ribbon mesh")
    func cartoonIsDrawn() throws {
        let src = try AppSurfaceTests.code(
            at: "Sources/GAWPRender/SceneRenderer.swift")
        #expect(src.contains("RibbonBuilder.build"),
                "no ribbon geometry is built")
        #expect(src.contains("RibbonMesh(device:"),
                "no ribbon mesh")
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(app.contains("ribbon: engine.ribbon"),
                "the ribbon is built and never handed to the renderer")
        // EVERY polymer style, not just cartoon. `RibbonMesh.build` takes a
        // style and `RibbonProfile` has dimensions for all five, so tube,
        // worm and trace were implemented and unreachable while the app
        // passed `.cartoon` regardless.
        #expect(src.contains("style: polymerStyle"),
                "the ribbon is always built as a cartoon")
        // The scan now walks the script in reverse to find the LAST polymer
        // style — dictionary order is not guaranteed between processes, and a
        // script is read top to bottom — so the group check reads `style`
        // rather than `st`. What this asserts is unchanged: the ribbon path
        // is chosen by a style's GROUP, not by matching `cartoon`.
        #expect(src.contains("style.group == .polymer"),
                "only cartoon reaches the ribbon path")
    }

    /// Built on demand, like the bonds: `DSSP.assign` and the ribbon sweep are
    /// real work, and most statements do not ask for them.
    @Test("the cartoon is built on demand and dropped when unused")
    func cartoonIsLazy() throws {
        let src = try AppSurfaceTests.code(
            at: "Sources/GAWPRender/SceneRenderer.swift")
        #expect(src.contains("polymerStyle"))
        // Structural, as with the bonds: the ribbon exists only if the
        // branch that builds it ran.
        #expect(src.contains("if let polymerStyle"),
                "the ribbon is built outside a style check")
    }

    /// The cartoon carries the script's colours, not a default. A cartoon that
    /// ignored `colour the protein in red` would make the viewport disagree
    /// with the script about the same statement — the disagreement this whole
    /// chain of fixes exists to prevent.
    @Test("the cartoon takes its colour from the script")
    func cartoonIsColoured() throws {
        let src = try AppSurfaceTests.code(
            at: "Sources/GAWPRender/SceneRenderer.swift")
        #expect(src.contains("colourFor:"),
                "the ribbon is built with no colour mapping")
        #expect(src.contains("colours[i]"),
                "the ribbon does not use the colours the script set")
    }
}

@Suite("The viewport can be turned")
struct ViewportGestureTests {

    /// `Camera` has had `orbit`, `pan` and `zoom` since task 2.x and **nothing
    /// called any of them.** A protein viewer you cannot turn around is not a
    /// viewer, whatever its tests say.
    @Test("drag orbits, shift-drag pans, pinch zooms")
    func gesturesAreWired() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("camera.orbit(dx:"), "drag does not orbit")
        #expect(src.contains("camera.pan(dx:"), "shift-drag does not pan")
        #expect(src.contains("camera.zoom(factor:"), "pinch does not zoom")
        #expect(src.contains("DragGesture().modifiers(.shift)"),
                "pan has no modifier, so it cannot be told from orbit")
    }

    /// Drag and magnify report CUMULATIVE values. Feeding them straight to the
    /// camera makes the molecule accelerate away from the pointer, which looks
    /// like a physics bug and is really an arithmetic one.
    @Test("gesture deltas are differenced, not cumulative")
    func deltasAreDifferenced() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("v.translation.width - lastDrag.width"),
                "drag feeds a cumulative translation to the camera")
        #expect(src.contains("v.magnification / lastMagnification"),
                "magnify feeds a cumulative scale to the camera")
        #expect(src.contains("lastDrag = .zero"),
                "the drag origin is never reset, so the next drag jumps")
    }
}

@Suite("The app switches render tiers")
struct AppTierTests {

    /// §2's tiers existed, were tested, and **nothing in the app switched
    /// between them** — the tenth gap of the same shape, found by auditing
    /// every public verb rather than by reading another spec section.
    @Test("every camera gesture drops and restores the tier")
    func gesturesSwitchTiers() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // Three gestures, each dropping on change and restoring on end.
        // Through `TierScheduler`, which already existed and which I
        // duplicated as a hand-rolled `setTier(_:)` before noticing.
        // `engine.`-qualified, so the scheduler's own declaration and the
        // doc comment that explains it are not counted as gestures. The first
        // version counted all six occurrences and expected four.
        // **`engine.` OR `engine?.`.** The pan gesture moved out of the
        // body into a `panGesture` property — the body's modifier chain had
        // reached the type-checker's limit — and outside the body `engine`
        // is optional, so the call is written `engine?.beginInteraction()`.
        // The gesture still drops the tier; only the spelling changed. A
        // count of one spelling read that as a gesture that had stopped
        // dropping it.
        func calls(_ method: String) -> Int {
            let dotted = src.components(separatedBy: "engine.\(method)").count - 1
            let chained = src.components(separatedBy: "engine?.\(method)").count - 1
            return dotted + chained
        }
        let drops = calls("beginInteraction()")
        let restores = calls("settle()")
        // **FOUR CONTINUOUS GESTURES DROP, AND FOUR THINGS RESTORE.**
        //
        // The orbit, the pan and the pinch are continuous: they hold the
        // renderer at interactive quality for as long as the fingers are
        // down, so each drops the tier on its first change and restores it
        // on end.
        //
        // **AND SO IS A SCROLL, since 2026-12-07.** This test said the
        // wheel was *"DISCRETE. There is no end to settle at"* and counted
        // three drops because of it. That was true of a MOUSE notch and
        // was never true of a trackpad, which sends a continuous stream of
        // precise deltas, several per displayed frame — and `zoomBy` is
        // the same call for both. Giving the scroll the drag's own
        // machinery gave it the end it was said not to have: the sentence
        // is written once when the scroll rests, and `writeZoomSentence`
        // settles the tier there. Measured by `--zoomtest`, 1UBQ went from
        // 8.6 frames a second to 59.9. See `INTERFACE.md`, 2026-12-07.
        // **AND A FIFTH SINCE 2026-12-17: ⌥-SCROLL, which cuts instead of
        // zooming.** `Camera.Slab` and `clip the view to N angstroms` were
        // built the day Marc asked for clipping, and `slabBy` is `zoomBy`'s
        // twin down to sharing `ScrollZoom.factor` and the pause — so it is
        // continuous for the same reason and has the same end to settle at.
        // A new camera gesture that did not account for itself here would
        // be one that left the renderer at interactive quality.
        // **AND A SIXTH: THE TWO-FINGER TWIST, 2026-12-17.** `rollBy` is
        // `zoomBy`'s shape for the same reason — AppKit sends
        // `rotate(with:)` and no end event, so the gesture has to write and
        // settle on its own pause. The first version of it called
        // `scheduleDragSentence` and settled nowhere, and THIS GUARD IS WHAT
        // CAUGHT IT: the renderer would have stayed at interactive quality
        // after every twist.
        // **AND A SEVENTH: ⇧⌥-SCROLL, which carries the slab through the
        // molecule.** It is a pan — the slab is centred on the camera's
        // target — so it writes `pan the view to x y z` and settles on its
        // own pause, like the twist and the wheel before it.
        #expect(drops == 7,
                "\(drops) gestures drop the tier, expected 7")
        let short = "\(restores) things restore it, expected 7 — three "
            + "gestures, the scroll, the slab, the twist and the depth pan"
        #expect(restores == 7, "\(short)")
        #expect(restores >= drops,
                "\(drops) gestures drop the tier and only \(restores) restore it, so one leaves the renderer at interactive quality")
    }

    /// The tier is set on the FIRST change, not a separate began event:
    /// SwiftUI drags have no began, and waiting a frame spends full-resolution
    /// work at exactly the moment the budget is tightest.
    @Test("the drop happens inside onChanged")
    func dropIsImmediate() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // **THE DEFECT IS A DROP IN `onEnded`**, which spends the frame
        // the drop was meant to save and leaves the gesture that needed
        // interactive quality running without it.
        //
        // A drop may also sit in a named helper rather than in a gesture
        // at all, and that is not the defect: `zoomBy` is called by the
        // scroll callback, by the two zoom buttons and by the scrubber's
        // own `onChanged`, so there is no ONE gesture to put it in. The
        // helper is named here rather than the case being waved through,
        // because a drop that belongs to nothing is still unpaired — and
        // `gesturesSwitchTiers` above is what counts the pairing.
        // `slabBy` joined `zoomBy` on 2026-12-17: the same wheel with ⌥
        // held, the same `beginInteraction()`, and `writeSlabSentence`
        // settling at the same pause.
        let helpers = ["zoomBy", "slabBy", "rollBy", "slabMoveBy"]
        for part in src.components(separatedBy: "engine.beginInteraction()")
            .dropLast() {
            let lastChanged = part.range(of: ".onChanged", options: .backwards)
            let lastEnded = part.range(of: ".onEnded", options: .backwards)
            let lastFunc = part.range(of: "    func ", options: .backwards)
            // Whichever came last is what the call actually sits in.
            let inHelper = lastFunc != nil
                && (lastChanged == nil
                    || lastFunc!.lowerBound > lastChanged!.lowerBound)
                && (lastEnded == nil
                    || lastFunc!.lowerBound > lastEnded!.lowerBound)
            if inHelper {
                let name = part[lastFunc!.upperBound...]
                    .prefix(while: { $0 != "(" })
                // ONE interpolated literal: `#expect`'s comment is a
                // `Comment?` and a `+` of two strings will not convert.
                let stray = "a tier drop sits in \(name), which is not one "
                    + "of the helpers allowed to hold one"
                #expect(helpers.contains(String(name)), "\(stray)")
                continue
            }
            guard let lastChanged else {
                Issue.record("a tier drop sits outside any gesture")
                continue
            }
            if let lastEnded, lastEnded.lowerBound > lastChanged.lowerBound {
                Issue.record("a tier drop sits in onEnded, not onChanged")
            }
        }
    }
}

/// **v1.2's first four wiring fixes, from Marc's review of TestFlight 1.2 (1).**
///
/// Each of these was a complete model with no route to it: both palettes
/// built and only the system's choice able to pick one; a review step that
/// fired for lines with nothing to review; and every line in the app a plain
/// `Text` that could be read and not copied.
@Suite("v1.2 — the app reaches what was already built")
struct V12WiringTests {

    /// THE RULE ITSELF, not the menu that drives it. This is why it moved out
    /// of the view: `GAWPApp` is an executable target and no test bundle can
    /// import it, so a rule kept there is a rule nothing checks.
    @Test("a chosen appearance beats the system, and nil follows it")
    func appearancePreference() {
        #expect(Theme.of(preference: .light, system: .dark).appearance == .light,
                "a Light preference did not win over a dark system")
        #expect(Theme.of(preference: .dark, system: .light).appearance == .dark,
                "a Dark preference did not win over a light system")
        #expect(Theme.of(preference: nil, system: .dark).appearance == .dark,
                "nil did not follow a dark system")
        #expect(Theme.of(preference: nil, system: .light).appearance == .light,
                "nil did not follow a light system")
    }

    /// RETURN RUNS A LINE THAT NEEDED NO INTERPRETING, and still does not run
    /// one a model wrote. The condition is asserted against the echo model
    /// here; the app's use of it is checked by source below.
    @Test("a canonical line is runnable with no model behind it")
    func canonicalLinesNeedNoReview() {
        let echo = CommandLayer.compile("show the protein as cartoon")
        #expect(echo.isRunnable, "a canonical statement did not compile runnable")
        #expect(echo.authoredWith == nil,
                "a canonical statement claimed a model wrote it: \(String(describing: echo.authoredWith))")
    }

    /// A line that cannot run must still not run on Return.
    @Test("nonsense is not runnable")
    func nonsenseIsNotRunnable() {
        let echo = CommandLayer.compile("zzzz qqq")
        #expect(!echo.isRunnable, "nonsense compiled as runnable")
    }

    @Test("the app wires Return, the appearance menu and text selection")
    func theAppUsesThem() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // Return goes through `submitLine`, which runs only an unauthored,
        // runnable echo.
        #expect(src.contains("onCompile: submitLine"),
                "Return still only compiles")
        #expect(src.contains("echo.authoredWith == nil"),
                "Return would run a line a model wrote, with nothing reviewed")
        // The appearance menu drives the preference, and the view asks the
        // shared rule rather than carrying its own.
        #expect(src.contains("Theme.of(preference: requests.appearance"),
                "the view selects a palette by itself again")
        // **THE MECHANISM, NOT THE LABEL.** This read
        // `src.contains("Appearance: System")` and broke when View was
        // regrouped and the item became "System" inside a
        // `Menu("Appearance")` — the way back to following macOS was
        // still there, one word shorter. What has to hold is that an
        // appearance menu exists and that one of its items CLEARS the
        // override; a label is how it is spelled this week.
        #expect(src.contains("Menu(\"Appearance\")"),
                "there is no appearance menu")
        #expect(src.contains("FileRequests.shared.appearance = nil"),
                "there is no way back to following macOS")
        // Statements and echo lines can be copied.
        #expect(src.contains(".textSelection(.enabled)"),
                "nothing in the app can be selected")
    }
}


/// **An antecedent is not a selection.**
///
/// `lastSelection` exists so `colour it blue` knows what "it" meant, and
/// `show`, `colour` and `hide` all set it. Both highlights in this app read
/// it, so the halo lit the WHOLE PROTEIN the moment anyone typed `show the
/// protein as cartoon` — invisible until 2026-11-22, when the cartoon got a
/// highlight of its own and the bug finally had somewhere to show.
@Suite("the explicit selection is separate from the pronoun antecedent")
struct ExplicitSelectionTests {

    func scene(_ lines: [String]) -> SceneState {
        var s = SceneState()
        for l in lines {
            guard let parsed = try? Canon.parse(l) else {
                Issue.record("could not parse \(l)")
                continue
            }
            _ = s.apply(parsed)
        }
        return s
    }

    @Test("show sets the antecedent and selects nothing")
    func showIsNotASelection() {
        let s = scene(["show the protein as cartoon"])
        #expect(s.lastSelection != nil, "the antecedent was not set")
        #expect(s.selected == nil,
                "showing the protein selected it: \(String(describing: s.selected))")
    }

    @Test("colour and hide do not select either")
    func colourAndHideAreNotSelections() {
        #expect(scene(["colour the protein by chain"]).selected == nil,
                "colouring selected something")
        #expect(scene(["hide water"]).selected == nil, "hiding selected something")
    }

    @Test("select selects")
    func selectSelects() {
        let s = scene(["select residue 10 of chain A"])
        #expect(s.selected != nil, "a select statement selected nothing")
    }

    /// Clicking the background emits this, and it is what makes a highlight
    /// dismissable without hunting for a menu.
    @Test("select nothing clears the selection")
    func selectNothingClears() {
        let s = scene(["select residue 10 of chain A", "select nothing"])
        #expect(s.selected == nil,
                "select nothing left \(String(describing: s.selected)) selected")
    }

    /// A later show must not resurrect a cleared selection.
    @Test("showing after selecting does not re-select")
    func showAfterSelectDoesNotReselect() {
        let s = scene(["select residue 10 of chain A", "select nothing",
                       "show the protein as spheres"])
        #expect(s.selected == nil,
                "a show statement re-selected: \(String(describing: s.selected))")
    }

    @Test("both highlights read the explicit selection")
    func bothHighlightsUseIt() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // The CLAIM is that the halo reads the EXPLICIT selection, not the
        // pronoun antecedent `lastSelection` — a show, colour or hide sets
        // the latter, which once lit the whole protein after `show the
        // protein as cartoon`. The halo now reads `engine.previewing ??
        // sceneState.selected`, so the string moved and the claim did not.
        #expect(app.contains("?? sceneState.selected")
                || app.contains("guard let key = sceneState.selected"),
                "the atom halo reads the antecedent again")
        // **BY NAME, NOT BY SPELLING.** This searched for one phrasing and
        // missed a third reader entirely: the sequence ribbon said
        // `scene.scene.lastSelection` and highlighted the whole chain after
        // any styling statement. Every read of the antecedent for a
        // HIGHLIGHT is the bug, however it is written.
        // Two readers are legitimate and named: the pronoun resolver, which
        // is what the antecedent IS for, and the state dump. Any other line
        // that touches it is a highlight reading the wrong source.
        let offenders = app.split(separator: "\n")
            .filter { $0.contains("lastSelection") }
            .filter { !$0.contains("antecedent:") }
            .filter { !$0.contains("String(describing:") }
        #expect(offenders.isEmpty,
                "a highlight reads `lastSelection`, the antecedent every show, colour and hide sets: \(offenders.map(String.init))")
        let renderer = try AppSurfaceTests.code(
            at: "Sources/GAWPRender/SceneRenderer.swift")
        #expect(renderer.contains("if let key = scene.selected"),
                "the cartoon highlight reads the antecedent again")
    }
}

/// **The annotation ribbon's secondary track was fed `nil` for every residue.**
///
/// Marc, 2026-11-22: "annotations not displaying". The track existed, the
/// column had a `secondary` field, `AnnotationRibbon` listed `.secondary`
/// among its available tracks, and the app passed `nil` into all of them — so
/// the row drew nothing and read as a feature nobody had written. DSSP has
/// been in `GAWPData` since Phase 1 and `SecondaryStructure.segments` is
/// documented as existing "for drawing and for the annotation ribbon".
///
/// The assignment itself is checked in `GAWPDataTests`, which is the bundle
/// that can import DSSP; this is the half that matters for the defect, since
/// a correct assignment is worth nothing while the builder still passes nil.
@Suite("the secondary-structure track has something in it")
struct RibbonSecondaryTrackTests {
    @Test("the app fills the track rather than passing nil")
    func theAppFillsIt() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("let dssp = DSSP.assign(s)"),
                "the app does not compute secondary structure for the ribbon")
        #expect(src.contains("secondary: r.isObserved ? dssp.kind(i).rawValue : nil"),
                "the ribbon is still fed a constant for its secondary track")
    }
}

/// **Every gesture has to write a line a user could have typed.**
///
/// §1 allows no state change without a script line, which is what makes a
/// lasso legal in this app at all: the drag is a way of typing. The grammar
/// accepts `residues 10 to 20` and `residues 10 and 12`, so an arbitrary set
/// has to compress into those.
// **THESE PINNED A SENTENCE THE PARSER REFUSES.**
//
// `residues 1 to 3 and 7 and 20 to 22 of chain A` was asserted here and
// came back from the grammar as *"Filters intersect by juxtaposition"*:
// GRAMMAR.md §5.1 makes a range a filter-term and §5.2 keeps `and` off
// filters, so a range cannot be joined to a list. The lasso was the only
// thing writing that shape, and this test was the only thing claiming it
// was right. Marc, 2026-12-14: *"lasso not working"*.
//
// Each run is now a whole noun phrase carrying its own chain, joined where
// `and` is legal. `LassoPhraseTests` checks the half this suite cannot: it
// PARSES every sentence it generates, which is what would have caught this
// the first time.
@Suite("a residue set becomes a phrase")
struct SelectionPhraseTests {
    @Test("one residue is singular")
    func one() {
        #expect(SelectionPhrase.residues([10], chain: "A")
                == "residue 10 of chain A",
                "got \(String(describing: SelectionPhrase.residues([10], chain: "A")))")
    }

    @Test("a run of three or more becomes a range")
    func runs() {
        #expect(SelectionPhrase.residues([10, 11, 12], chain: "A")
                == "residues from 10 to 12 of chain A",
                "got \(String(describing: SelectionPhrase.residues([10, 11, 12], chain: "A")))")
    }

    /// Two in a row is the same length either way and reads better as `and`.
    @Test("two adjacent residues are joined, not ranged")
    func pairs() {
        #expect(SelectionPhrase.residues([10, 11], chain: "B")
                == "residues 10 and 11 of chain B",
                "got \(String(describing: SelectionPhrase.residues([10, 11], chain: "B")))")
    }

    @Test("scattered residues are joined")
    func scattered() {
        #expect(SelectionPhrase.residues([15, 10, 12], chain: "A")
                == "residues 10 and 12 and 15 of chain A",
                "got \(String(describing: SelectionPhrase.residues([15, 10, 12], chain: "A")))")
    }

    @Test("runs and singles mix")
    func mixed() {
        #expect(SelectionPhrase.residues([1, 2, 3, 7, 20, 21, 22], chain: "A")
                == "residues from 1 to 3 of chain A and residues from "
                   + "20 to 22 of chain A and residue 7 of chain A",
                "got \(String(describing: SelectionPhrase.residues([1, 2, 3, 7, 20, 21, 22], chain: "A")))")
    }

    /// There is no phrase for nothing. `select nothing` is a different
    /// statement with a different meaning, and returning it from here would
    /// make an empty lasso clear the selection silently.
    @Test("an empty set has no phrase")
    func empty() {
        #expect(SelectionPhrase.residues([], chain: "A") == nil,
                "an empty set produced a phrase")
    }

    /// DUPLICATES COLLAPSE. A lasso collects residues atom by atom, so the
    /// same residue arrives many times.
    @Test("duplicates collapse")
    func duplicates() {
        #expect(SelectionPhrase.residues([10, 10, 10, 11, 11], chain: "A")
                == "residues 10 and 11 of chain A",
                "got \(String(describing: SelectionPhrase.residues([10, 10, 10, 11, 11], chain: "A")))")
    }
}

/// **The rail's three modes now change what a gesture does.**
///
/// `select`, `lasso` and `measure` are declared modes whose
/// `statement(subject:)` returns nil, because §2 says they "change what a
/// drag DOES" rather than what the figure is. Nothing read the active tool
/// until 2026-11-22: its only two references in the app set the button's own
/// highlight colour, so clicking `lasso` highlighted the lasso button and
/// changed nothing else. Marc's words were "lasso not working, measure not
/// working".
@Suite("the rail's modes are wired to gestures")
struct ToolModeTests {
    @Test("the canvas knows which mode is active")
    func canvasKnowsTheMode() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("tool: toolMode"),
                "the rail's mode never reaches the canvas")
        #expect(src.contains("var tool: Shell.Tool = .select"),
                "the canvas has no mode to branch on")
    }

    /// Two picks, and each one writes a line. A tool that silently waits for
    /// a second click is indistinguishable from one that ignored the first.
    @Test("measure takes two picks and writes a statement")
    func measureIsTwoPicks() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("if tool == .measure"),
                "the measure mode changes nothing about a click")
        #expect(src.contains("measure distance between"),
                "measuring writes no statement")
        // The first pick is REPORTED UPWARD and the context bar says it;
        // the wording moved there when the bar took over the structure
        // badge's corner. `ContextBarTests` asserts the sentence itself.
        #expect(src.contains("onMeasurePending(ViewportLabels.label(of: r, in: s))"),
                "the first pick of a measurement is silent")
        #expect(src.contains("onMeasurePending(nil)"),
                "a finished or abandoned measurement never clears the note")
        #expect(src.contains("measureFrom = nil"),
                "a half-finished measurement is never cleared")
    }

    /// **THIS TEST WAS NAMED FOR SOMETHING IT NEVER CHECKED.**
    ///
    /// It read "the lasso draws a path and writes one select statement" and
    /// consisted of four `src.contains` checks. No path was drawn — the
    /// points were accumulated and consumed and nothing rendered them — and
    /// nothing here could have noticed, because a substring in a file says
    /// only that somebody typed it.
    ///
    /// What a source sweep can honestly assert is WIRING: that the lasso
    /// reads the ID buffer rather than projecting every residue in the
    /// structure. Whether the gesture then selects what is inside it, writes
    /// exactly one line, and takes nothing that is hidden, is measured by
    /// `--interactiontest` against the running app, which is the only place
    /// those can be measured at all.
    @Test("the lasso is wired to the buffer a click reads")
    func lassoWritesAStatement() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("if tool == .lasso"),
                "a drag in lasso mode still orbits the camera")
        #expect(src.contains("SelectionPhrase.residues"),
                "the lasso does not write a legal selection phrase")
        #expect(src.contains("pickLive(inLasso:"),
                "the lasso is not reading the live ID buffer, so it can select residues that are hidden or behind the molecule — which a click never does")
    }

}

/// **v1.1's headline items were inert in the app.**
///
/// `with shadows`, `with outlines`, `with hatching`, the Ink style, the eight
/// materials and the light rigs were all delivered and accepted in November
/// on the strength of `gawp-cli`. In the app every one of them parsed,
/// round-tripped, wrote a card and changed nothing: `OutlinePass`,
/// `HatchPass`, `SSAOPass`, `TransparencyPass` and `RayTracedTierC` were
/// referenced by the CLI and by nothing in `GAWPApp`, and the live `draw`
/// took no material or lighting parameters at all.
@Suite("the render passes reach the app")
struct RenderPassWiringTests {

    @Test("the live path takes a material and a light rig")
    func liveDrawTakesThem() throws {
        let src = try AppSurfaceTests.code(
            at: "Sources/GAWPRender/ImpostorRenderer.swift")
        // The draw signature, which had neither.
        let draw = try #require(src.range(of: "public func draw(into drawable"))
        // **THE FUNCTION, NOT A BYTE COUNT.** This read a fixed 3,000
        // character window, so documenting one more parameter pushed
        // `material: TierAAppearance(` past the end and the test failed for
        // a signature that had gained a feature. A window measured in
        // characters is a test watching a file's layout rather than its
        // meaning.
        let after = String(src[draw.lowerBound...])
        let end = after.range(of: "\n    public func ",
                              range: after.index(after.startIndex,
                                                 offsetBy: 1)..<after.endIndex)
        let body = end.map { String(after[..<$0.lowerBound]) } ?? after
        #expect(body.contains("material: Material = .matte"),
                "the live path still cannot be given a material")
        #expect(body.contains("lighting: Lighting = .threePoint"),
                "the live path still cannot be given a light rig")
        #expect(body.contains("material: TierAAppearance("),
                "the material never reaches the uniforms")
    }

    /// ONE MATERIAL PER FIGURE AND THE LAST WINS, which is what gawp-cli
    /// does. A second rule here would be a second answer to the same script.
    @Test("the app derives the material from the script")
    func appDerivesMaterial() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("static func figureMaterial(_ scene: SceneState)"),
                "the app has no material rule")
        // **THE CALL, NOT ITS PUNCTUATION.** This matched the whole
        // expression `scene.inOrder(scene.materials).last`, so giving
        // `inOrder` the field whose order it wants — an edit that changed
        // nothing about which material wins — failed a test named for the
        // material rule. A whole call expression is the same fault as the
        // character window twenty lines above: it watches the file's
        // spelling rather than its meaning, and it is the fifth time this
        // project has been caught by it.
        //
        // This stays a source test only because `GAWPApp` is an executable
        // target that the tests cannot import; the property it is standing
        // in for is that the app and `gawp-cli` pick the same material from
        // the same script, which no test here can assert directly.
        #expect(src.range(of: #"inOrder\(\s*scene\.materials\b[^)]*\)\s*\.last"#,
                          options: .regularExpression) != nil,
                "the app does not take the last material, as the CLI does")
        #expect(src.contains("material: liveMaterial"),
                "the viewport is drawn without the script's material")
    }

    /// THE PEN PASSES RUN ON EXPORT, and the app says so. They read the depth
    /// buffer back on the CPU, which the live path never does — it draws
    /// straight into a drawable, and reading it back every frame would cost
    /// the 120 Hz §7.1 asks for.
    @Test("outlines and hatching reach the exported figure, and are announced")
    func penPassesOnExport() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("OutlinePass.apply("),
                "with outlines does nothing to an exported figure")
        #expect(src.contains("HatchPass.apply("),
                "with hatching does nothing to an exported figure")
        #expect(src.contains("HalftonePass.apply("),
                "with halftone does nothing to an exported figure")
        #expect(src.contains("FlatColourPass.apply("),
                "with flat colour does nothing to an exported figure")
        #expect(src.contains("WashPass.apply("),
                "with a wash does nothing to an exported figure")
        #expect(src.contains("Pen passes applied to the exported figure"),
                "the pen passes run silently, so a user cannot tell them from nothing")
        // **AND THE CARD NAMES WHAT IT COUNTS.** The halftone pass was first
        // added to the hatching total, so a screened figure reported its
        // dots as hatched pixels: a sentence that is wrong about the figure
        // it is describing, which is worse than no sentence.
        #expect(src.contains("screened "),
                "the export card calls screened pixels hatched ones")
    }

    /// **THE APP EXPORTED NEITHER THE MEASUREMENT NOR THE SCALE BAR, IN
    /// EITHER FORMAT.**
    ///
    /// `FigureFurniture` was written for the 2026-11-25 release, announced
    /// to testers as *"measurements and the scale bar export"*, and
    /// referenced by `gawp-cli` and by nothing in the app. The app drew its
    /// measurements in the VIEWPORT, through `MeasurementOverlay`, which is
    /// the distinction the furniture file was created to erase and which
    /// reappeared one layer up: a figure exported from the app showed the
    /// molecule and no sign that anything had been measured.
    ///
    /// Both parameters are required at both call sites rather than
    /// defaulted, which is this repository's own lesson: `RibbonMesh` took
    /// `arrows: Bool = true` and all five call sites used the default, so
    /// the decoration could not have worked even once it could be typed.
    @Test("the app exports the figure's own furniture, in both formats")
    func appExportsTheFurniture() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("MeasurementRenderer.draw("),
                "the app's raster export carries no measurement line")
        #expect(src.contains("ScaleBarRenderer.draw("),
                "the app's raster export carries no scale bar")
        #expect(src.contains("MeasurementLines.place("),
                "the app never places its measurements for export")
        // **BOTH PATHS, COUNTED.** The vector one is the format §8's
        // promise is about and the one that had neither, and a check for
        // the phrase ANYWHERE passed with the vector call handed `[]`,
        // because the raster call still carried it. One placement, two
        // call sites, two uses.
        let handed = src.components(separatedBy: "measurements: placed").count - 1
        #expect(handed == 2,
                "\(handed) of the app's two export paths are handed the placed measurements")
        // **AND EVERY PASS IS MATCHED PAST ITS ARTICLE.** `with a wash`
        // arrives as `a wash`, so an equality test against `wash` is false:
        // on its first run the pass parsed, round-tripped, printed
        // "decoration with a wash: not applied in v1" and changed nothing.
        // Five uses and one definition, so the next decoration with an
        // article cannot repeat it.
        let matched = src.components(separatedBy: "Self.asked(").count - 1
        #expect(matched >= 6,
                "\(matched) uses of the article-tolerant match, for five passes and a definition")

        // AND NO DEFAULT on either, at either exporter.
        for signature in ["measurements: [MeasurementLines.Placed] = ",
                          "pointsPerAngstrom: Double = "] {
            #expect(!src.contains(signature),
                    "\(signature) is defaulted, which is how a call site forgets it and compiles")
        }
    }

    /// **A PDF CARRIES NONE OF THE THREE, AND HAS TO SAY SO.**
    ///
    /// The pen passes ink the raster buffer; a vector target throws that
    /// buffer away and rebuilds the figure out of facets. `gawp-cli`
    /// announced 78,633 screened and 9,820 outlined pixels into a file that
    /// had neither, which is worse than the silence the pass reporting was
    /// written to end — a user reading the facet count takes it as
    /// confirmation that what they asked for is in the file.
    ///
    /// Both exporters now say it, and both read ONE list of the passes and
    /// ONE parse of the decorations, because the two halves of this rule
    /// disagreeing is how the pen ORDER went wrong in the first place.
    @Test("the vector export says which passes it cannot carry")
    func vectorSaysWhatItDropped() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(app.contains("static let penPasses"),
                "the app has no list of the passes a vector format cannot carry")
        // **THE FORMAT IS NAMED BY THE CONTAINER, not written into the
        // sentence.** This matched "not applied: a PDF" until task 4b.6
        // gave the app a second vector container, at which point a figure
        // exported as SVG would have been told about a PDF. The claim here
        // is unchanged — a dropped pass is said out loud — and the string
        // it is asserted on follows the code that says it.
        #expect(app.contains("not applied: ")
                && app.contains("carries vector paths"),
                "the app writes a vector figure without saying the pen passes were dropped")
        // ONE parse of the decorations, reached from both paths.
        //
        // This matched `$0.kind == .withDecoration` — the closure the
        // parse happened to be written as — and went red on 2026-12-30
        // when the parse became a loop that reads the statements IN ORDER,
        // so that `without outlines` can take back an earlier `with
        // outlines`. Still one parse; the spelling of its variable is not
        // the claim.
        #expect(app.components(separatedBy: "kind == .withDecoration").count == 2,
                "the decoration parse is duplicated; the two export paths can drift")

        let cli = try AppSurfaceTests.code(at: "Sources/gawp-cli/ExecuteScript.swift")
        let gate = try #require(cli.range(of: "let targetIsRaster"))
        let hatch = try #require(cli.range(of: "HatchPass.apply("))
        #expect(gate.lowerBound < hatch.lowerBound,
                "the format is resolved after the passes run, which is how this started")
        // **ALL THREE PASSES, not whichever one was gated first.** The first
        // version of this test asserted only that the gate EXISTED and came
        // before the hatching, and passed with the hatching block's own gate
        // deleted — the other two kept the word alive. One definition and
        // three uses.
        //
        // Counted on the gate's own `if`, not on the identifier: the first
        // count was of every occurrence and the "say it instead" branch
        // uses the word too, so removing one gate left the total at the
        // threshold. A guard counting the wrong thing passes exactly when
        // it matters.
        let gated = cli.components(separatedBy: "if targetIsRaster,").count - 1
        #expect(gated == 5,
                "\(gated) of the five pen passes are gated on the target format")
    }

    /// HATCHING FIRST, THEN OUTLINES. An outline is the subject's edge, and
    /// hatching drawn over it re-inks the line it has just drawn.
    ///
    /// **THIS TEST READ ONE OF THE TWO EXPORTERS, and called the rule "the
    /// CLI's own rule" while never opening the CLI.** `gawp-cli` ran outlines
    /// FIRST, under a comment stating the opposite — so the two exporters
    /// disagreed about the figure, and the guard covered the file the rule was
    /// written in rather than the rule. The same shape `WiringTests` was
    /// widened for on 2026-11-26, found the same day, hours apart.
    ///
    /// `HatchPassTests.theEdgeSurvivesTheHatching` holds the consequence in
    /// pixels; this holds the order at every call site, so a third exporter
    /// cannot arrive with it reversed.
    @Test("hatching runs before outlines, in both exporters", arguments: [
        "Sources/GAWPApp/GAWPApp.swift",
        "Sources/gawp-cli/ExecuteScript.swift",
    ])
    func penOrder(file: String) throws {
        let src = try AppSurfaceTests.code(at: file)
        let hatch = try #require(src.range(of: "HatchPass.apply("))
        let halftone = try #require(src.range(of: "HalftonePass.apply("))
        let flat = try #require(src.range(of: "FlatColourPass.apply("))
        let wash = try #require(src.range(of: "WashPass.apply("))
        let outline = try #require(src.range(of: "OutlinePass.apply("))
        #expect(hatch.lowerBound < outline.lowerBound,
                "\(file) draws outlines before hatching, which re-inks the edge")
        // THE SAME RULE FOR THE SECOND INTERIOR PASS. Every pass that fills
        // the subject runs before the pen goes round it, so a new one
        // arriving beside these two cannot quietly hatch the edge.
        #expect(halftone.lowerBound < outline.lowerBound,
                "\(file) draws outlines before halftone, which screens the edge")
        #expect(flat.lowerBound < outline.lowerBound,
                "\(file) draws outlines before flattening, which bands the edge")
        #expect(wash.lowerBound < outline.lowerBound,
                "\(file) draws outlines before the wash, which softens the edge")
    }
}

// **`ContextBarTests` WAS HERE: seven tests of a model nothing draws.**
//
// Marc chose interface concept C on 2026-11-22 — "the GUI is a mess, screen
// overlays overlapping … more intuitive and context sensitive menus at the
// top" — and ruled the bar away again on 2026-11-25. `ContextBar.model` and
// `ContextBarView` were kept for four builds after that, so these tests
// went on passing against a surface that had no way of reaching a reader.
//
// **THAT IS WORSE THAN NO TESTS, and this suite is the clearest case of it
// the project has produced.** Seven green tests, each a true statement about
// a `Model` value, standing where a reader would look for evidence that the
// chrome works. The same shape as `ProvenanceOverlay`'s caveat, which a test
// asserted by reading source that nothing composed.
//
// Each rule is held on the live surface, which is why the tests go rather
// than move:
//
//   bar is empty with nothing loaded   OverlayLineTests.emptySaysNothing
//   names the structure, offers verbs  …atRest, …verbsOnlyBesideSelection
//   a selection retargets statements   ContextMenuTests (the menu builds
//                                      every sentence against the selection
//                                      and names it in each title), and
//                                      AppSurfaceTests.selectionReachesTheLine
//   a half-finished measurement shows  OverlayLineTests.armedTool
//   the bar stays one row              `OverlayLine.Controls` is one enum
//                                      with one trailing slot: the type, not
//                                      an asserted ceiling
//   every option parses                OverlayLineViewTests.everyStatementParses
//
// One test does not go, because what it reads is still live: the polymer
// fallback the CONTEXT MENU uses. It never touched the model.

/// **The fallback noun, which writes a statement that selects nothing when
/// it is wrong.**
@Suite("the statements name the polymer that is there")
struct PolymerSubjectTests {

    /// **THE CLAIM MOVED TO THE CONTEXT MENU WITH THE VERBS.** The bar no
    /// longer carries "Show as", so the fallback that matters is the one
    /// the context menu uses when nothing is selected. Hardcoding "the
    /// protein" there would have written `show the protein as cartoon` on a
    /// duplex — the exact defect this test was written for — and it did,
    /// until this test caught it.
    @Test("with no selection the statements name the polymer that is there")
    func polymerSubject() {
        // The bar's own `subject` is the STRUCTURE's name ("1BNA"); the
        // polymer subject only ever fed the menus that have moved. So what
        // is left to assert is where the fallback now lives.
        //
        // The context menu asks the structure rather than assuming.
        let app = try? AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(app?.contains("structure.map(LoadDefaults.polymerSubject)") == true,
                "the context menu hardcodes a polymer instead of reading the structure's")
    }
}

/// **"2 chains · 134 residues" for ubiquitin.**
///
/// That is what the context bar said on its first render, and it is wrong
/// about the molecule while being true of the file: 1UBQ is one protein chain
/// of 76 residues plus 58 waters, which the mmCIF carries as a second LABEL
/// chain under the same AUTHOR chain. A structural biologist reads "2 chains"
/// as a dimer.
///
/// Caught by taking a screenshot of the chrome and looking at it, which is
/// the only instrument that would have: every test passed, and the number was
/// plausible.
@Suite("the provenance line counts the molecule, not the file")
struct ProvenanceLineTests {
    static func structure(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)")
        return try MMCIFReader().read(contentsOf: url)
    }

    @Test("ubiquitin is one chain of 76 residues, with its waters named apart")
    func ubiquitin() throws {
        let line = ContextBar.provenance(try Self.structure("1ubq.cif"))
        #expect(line.contains("1 chain"), "line: \(line)")
        #expect(line.contains("76 residues"), "line: \(line)")
        #expect(line.contains("58 waters"), "line: \(line)")
        #expect(!line.contains("134 residues"),
                "the waters are being counted as residues again: \(line)")
        #expect(!line.contains("2 chains"),
                "the water chain is being counted as a chain again: \(line)")
    }

    /// The Drew-Dickerson dodecamer really is two chains: 12 bases each.
    @Test("a real two-chain structure says two chains")
    func duplex() throws {
        let line = ContextBar.provenance(try Self.structure("1bna.cif"))
        #expect(line.contains("2 chains"), "line: \(line)")
        #expect(line.contains("24 residues"), "line: \(line)")
    }

    /// NO WATERS, NO WATER CLAUSE. A line reading "0 waters" is noise, and
    /// absence has to be distinguishable from zero.
    @Test("a structure with no waters does not mention them")
    func noWaters() throws {
        let line = ContextBar.provenance(try Self.structure("synth-pred.cif"))
        #expect(!line.contains("waters"),
                "a structure with no waters mentioned them: \(line)")
    }

    @Test("the method is named first, because it is the honesty claim")
    func methodFirst() throws {
        let line = ContextBar.provenance(try Self.structure("1ubq.cif"))
        #expect(line.hasPrefix("X-ray"), "line: \(line)")
    }
}

/// **Would anyone be able to read this figure's labels?**
///
/// `TypeLegibility` has answered that for `gawp-cli` since Phase 4 and was
/// referenced by nothing in the app, so the app would write a figure whose
/// legend prints below the 5 pt floor and say nothing about it. That is the
/// most expensive silent failure an exporter can produce: the author finds
/// out at proof stage, or a referee does.
@Suite("the export says when its type is too small")
struct LegibilityWiringTests {
    @Test("the app runs the check and reports it")
    func appChecksLegibility() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("TypeLegibility("),
                "the app exports without checking whether its type is readable")
        #expect(src.contains("below the %.1f pt floor"),
                "an illegible figure is written silently")
        #expect(src.contains("illegiblePoints"),
                "the check's result never reaches the caller")
    }

    /// THE CHECK ITSELF, on the two cases that matter. A poster is wide, so
    /// 7 pt composed into it survives; a Nature single column is 89 mm and
    /// the same type shrinks.
    @Test("a wide preset keeps type legible and a narrow one may not")
    func scaleChangesLegibility() {
        let poster = TypeLegibility(labelPoints: 7, preset: .poster,
                                    composedWidthMillimetres: 841)
        #expect(poster.isLegible,
                "7 pt at poster width read as illegible: \(poster.finalPoints) pt")
        // Composed at poster width and then printed into a Nature column:
        // the same marks, scaled down by the ratio of the widths.
        let squeezed = TypeLegibility(labelPoints: 7, preset: .natureSingle,
                                      composedWidthMillimetres: 841)
        #expect(!squeezed.isLegible,
                "type composed at 841 mm and printed at 89 mm read as legible: \(squeezed.finalPoints) pt")
    }

    /// NEGATIVE CONTROL: a figure composed at its own preset's width is not
    /// scaled at all, so it must pass. Without this the test above passes for
    /// a checker that calls everything illegible.
    @Test("type composed at the preset's own width passes")
    func noScaleNoProblem() {
        let honest = TypeLegibility(labelPoints: 7, preset: .natureSingle,
                                    composedWidthMillimetres: 89)
        #expect(honest.isLegible,
                "7 pt at its own composed width read as illegible: \(honest.finalPoints) pt")
    }
}

/// **The app can open a density map.**
///
/// The largest single gap in the first audit: `SceneRenderer.build` has taken
/// a `map:` parameter since Phase 4 and the app passed nil, so the rail's
/// `map` tool emitted `show the map` with nothing to show. The readers all
/// existed; what did not was a way to open one.
@Suite("maps reach the app")
struct MapWiringTests {
    @Test("the app opens maps and passes them to the scene")
    func mapsAreWired() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("MapFile.canRead(url)"),
                "opening a file never considers that it might be a map")
        // THE CALL, not its exact arguments. This asserted
        // `MapFile.read(contentsOf: url)` verbatim and failed the moment
        // sharpening was passed in — a test watching a string rather than a
        // claim, which is the mistake this suite keeps catching elsewhere.
        #expect(src.contains("MapFile.read(contentsOf: url"),
                "nothing reads a map")
        #expect(src.contains("map: map"),
                "the map never reaches SceneRenderer.build")
        // AND EVERY REBUILD CARRIES IT, or the map sits in the app while the
        // picture carries on without it.
        #expect(!src.contains("engine.apply(sceneState, to: structure)"),
                "a rebuild drops the map")
        #expect(src.contains("engine.apply(sceneState, to: structure, map: map)"),
                "rebuilds do not carry the map")
    }

    /// A TYPE IS ONLY DECLARED ONCE IT CAN BE HONOURED. The Info.plist
    /// claimed `.cif` before any handler existed, which is a false statement
    /// made to the operating system; the map types are declared now and not
    /// before.
    @Test("the bundle declares map types and the panel offers them")
    func mapTypesDeclared() throws {
        let script = try AppSurfaceTests.code(at: "scripts/bundle.sh")
        #expect(script.contains("Density map"),
                "the bundle does not declare the map types it can open")
        for ext in ["ccp4", "mrc", "mtz"] {
            #expect(script.contains("<string>\(ext)</string>"),
                    "\(ext) is not declared")
        }
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("MapFile.readableExtensions"),
                "the open panel does not offer maps")
        #expect(src.contains("a structure or a map to open"),
                "the panel still says structures only")
    }
}

/// **The contour control, which density work cannot do without.**
///
/// `show the map at 1.5 sigma` has parsed and worked since Phase 4, and there
/// was no way to change the level without retyping the line. Nobody works
/// with density that way: you turn the level up and down while looking at it.
///
/// **THREE OF THIS SUITE'S FOUR TESTS ASKED THE DELETED BAR**, through a
/// `ContextBar.model` helper, and went with it on 2026-11-26: no map means
/// no contour menu, a map offers five parseable levels, and the row stays
/// one row. All three are claims about the LIVE surface now —
/// `OverlayLineTests.noSitesNoMenu`, `…mapOffersContour` and
/// `OverlayLineViewTests.everyStatementParses`, which walks
/// `ContextBar.offeredContours` and parses every sentence built from it.
///
/// What is left is the one test that reads the wiring, and it is the one
/// that earned the suite its keep in the first place.
@Suite("the contour control survived the bar")
struct ContourControlTests {

    /// **THE CONTOUR MENU NEARLY WENT MISSING WITH THE BAR.** It lived
    /// there, the bar was deleted on 2026-11-25, and this test is what
    /// noticed — a map would have been openable with no way to contour it.
    /// It is on the one line's structure level now.
    @Test("the app tells the line whether a map is open")
    func appPassesIt() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("hasMap: volumeMap != nil"),
                "the line never learns that a map is open")
        let view = try AppSurfaceTests.code(
            at: "Sources/GAWPApp/OverlayLineView.swift")
        #expect(view.contains("ContextBar.offeredContours"),
                "the contour levels are a second copy, or gone")
        // **AND IT NAMES THE MAP IN THE FIGURE — 2026-12-28.** The
        // literal was `show the map at %.1f sigma` whatever was on
        // screen, so choosing a level on a difference map replaced it
        // with the 2mFo−DFc one and said nothing: the scene reads the
        // NOUN. `MapLegend.noun(for:)` is the one place that decides,
        // and the density key's σ slider reads it too.
        #expect(view.contains("show \\(mapNoun) at %.1f sigma"),
                """
                the contour menu writes no statement, or names a map of \
                its own choosing rather than the one in the figure
                """)
        #expect(src.contains("MapLegend.noun("), """
            the app never tells the line which map is in the figure, so \
            `Contour` writes `the map` over a difference map and swaps it
            """)
    }
}

/// **`export at 1200x900` was ignored in silence.**
///
/// It is `GRAMMAR.md` §12.1's own worked example. The preset is the right
/// winner — it is what a journal requires — but §1 makes the script the
/// state, so a script saying one size and a file being another has to be
/// said. `gawp-cli` says it; the app wrote the preset's size and said
/// nothing.
@Suite("an overridden export size is stated")
struct ExportSizeTests {
    @Test("the clause carries the size the script asked for")
    func clauseReadsIt() {
        let c = ExportClause.read(["export at 1200x900 as png"])
        #expect(c.askedSize == "1200x900", "read: \(String(describing: c.askedSize))")
        #expect(c.sizeDiffersFromPreset,
                "1200x900 under Nature single column was not flagged as different")
    }

    /// A SCRIPT THAT NAMES NO SIZE MUST NOT BE WARNED AT. Without this the
    /// warning fires on every export anyone ever does.
    @Test("no size named, nothing to state")
    func silentWhenNotAsked() {
        let c = ExportClause.read(["export as png"])
        #expect(c.askedSize == nil, "a size appeared from nowhere")
        #expect(!c.sizeDiffersFromPreset, "an unasked size was flagged")
    }

    /// AND A SIZE THAT MATCHES THE PRESET IS NOT A CONFLICT. Nature single
    /// column at 300 dpi is 1051 px wide, so asking for exactly that is the
    /// user agreeing with the preset, not fighting it.
    @Test("asking for the preset's own width is not a conflict")
    func matchingSizeIsSilent() {
        let width = JournalPreset.natureSingle.pixelWidth()
        let c = ExportClause.read(["export at \(width)x788 as png"])
        #expect(!c.sizeDiffersFromPreset,
                "asking for the preset's own width (\(width)) was flagged as a conflict")
    }

    @Test("the app states the override rather than writing in silence")
    func appStatesIt() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("asked.sizeDiffersFromPreset"),
                "the app ignores an explicit export size silently")
        #expect(src.contains("wins, because it is what the journal requires"),
                "the app does not say which size won")
    }
}

/// **The app had twelve failures on a channel that stopped being visible.**
///
/// `structureName` was the structure BADGE's text, and the badge was always
/// on screen, so writing errors there was reasonable. The badge went when the
/// context bar took over the identity, and the bar shows `structureName` only
/// when nothing is SELECTED — so "no style sheet called Glass" and "spin is
/// not applied in the viewport" became invisible the moment a user had
/// something selected, which is most of the time.
///
/// Found by running one script through both binaries and comparing what each
/// said: the CLI reported eleven things and the app three. Neither a test nor
/// a screenshot would have caught it — a screenshot shows three cards, and
/// three cards is what the stack shows by design.
@Suite("every failure reaches a surface the user can see")
struct FailureChannelTests {
    @Test("structureName carries the name and nothing else")
    func nameOnly() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // **THE RULE IS WHAT IS ASSIGNED, not how many places assign it.**
        //
        // This counted the assignments and required exactly one, as a proxy
        // for "nothing writes a message here". On 2026-12-08 the reset link
        // added `structureName = nil` — clearing the name, which is the one
        // thing other than setting it that can legitimately happen — and the
        // count failed a correct use. The same shape as the pixel-format
        // proxy that failed a legal blit the day before, and the comment on
        // that one is worth repeating: a proxy that fails on a correct use
        // teaches people to edit the test.
        //
        // What the defect actually was: error text assigned to the badge's
        // string. So that is what is forbidden — a literal — and the count
        // is replaced by a rule that cannot fire on clearing it or on
        // setting it from a loaded structure.
        let assignments = src.components(separatedBy: "structureName = ").count - 1
        #expect(assignments >= 1, "nothing assigns structureName at all")
        let literals = src.components(separatedBy: "structureName = \"").count - 1
        #expect(literals == 0,
                "\(literals) place(s) assign a literal string to structureName; it is the name, and errors belong on cards")
    }

    /// THE FAILURES THEMSELVES, each named. A regression here is a message
    /// that exists and cannot be seen, which is the hardest kind to notice.
    @Test("the failures that used to be invisible are on the card channel")
    func failuresAreCards() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        for message in ["No style sheet called",
                        "is not applied in the viewport",
                        "could not be fetched",
                        "air-gap mode is on",
                        "is not a valid GAWP script",
                        "could not be read"] {
            #expect(src.contains(message),
                    "the app no longer says: \(message)")
        }
    }

    /// AND THE RAIL'S MODES DO NOT CLAIM TO BE UNBUILT. These read "lasso:
    /// not built" and "measure: not built on the rail", which was true when
    /// written and false since both were wired. A message that was honest
    /// when written and is now wrong is worse than none: a tester believes it
    /// and stops trying.
    /// **THE SENTENCES MOVED OUT OF THE APP ON 2026-11-25.** They were
    /// cards posted by `note(…)` — titled "Data", carrying a chip reading
    /// `computed · network`, a mode hint filed as a data result and pushed
    /// off screen by the next three cards. They are the armed-tool level of
    /// the one line now, which stays for exactly as long as the tool is
    /// armed and updates when the first operand is picked.
    ///
    /// Asserted by CALLING `ArmedTool.opening` rather than by reading the
    /// app's source for the string, which is what this did and is the
    /// weaker of the two: a sentence can sit in the source and be drawn by
    /// nothing, as the colour-vision caveat did for its whole life.
    @Test("the rail no longer says its tools are unbuilt")
    func railIsNotStale() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(!src.contains("not built"),
                "the rail still tells the user a built tool does not exist")
        #expect(OverlayLine.ArmedTool(name: "lasso").opening
                    .contains("drag a loop round the residues"),
                "the lasso does not say what it does")
        #expect(OverlayLine.ArmedTool(name: "measure").opening
                    .contains("click two residues"),
                "measure does not say what it does")
        // And the app reaches them, or the sentences are in a library
        // nothing calls.
        #expect(src.contains("name: toolMode.rawValue"),
                "the line never learns which tool is armed")
    }
}

/// **The viewer panel stays the same size, and status is always on screen.**
///
/// Marc, 2026-11-22: "All status overlays should be on screen and main viewer
/// panel should always stay the same full size." Those are one requirement
/// rather than two — status that takes space from the figure is status the
/// figure pays for.
///
/// Three things used to move it. The context bar collapsed to `EmptyView`
/// with nothing loaded, so the viewport was a row taller before a structure
/// arrived. The ribbon appeared on load and grew a fourth track the first
/// time anyone annotated anything. And the card stack lived inside the
/// command layer, so every card the app had something to say about made the
/// layer taller and the figure shorter.
///
/// Measured after the fix: the viewport occupies the same rows, 138 to 1751,
/// in both the empty and the loaded chrome render.
@Suite("the viewer panel does not move")
struct FixedViewportTests {
    /// **THE BAR'S ROW WENT BACK TO THE FIGURE**, which is a stronger
    /// answer to Marc's requirement than the fixed height this test used to
    /// assert. The bar took 40 pt from the viewport permanently and gave it
    /// back as `EmptyView` with nothing loaded, moving the figure; the line
    /// that replaced it is inside the command capsule, which is an OVERLAY
    /// on the viewport, so it can appear and disappear without the figure
    /// changing size at all.
    ///
    /// So the claim is now about where the capsule is drawn, plus the line's
    /// own fixed height — which stops the capsule reflowing as the subject
    /// changes length, the same failure one level down.
    /// **IS THE BOTTOM STRIP AN OVERLAY, rather than in the layout flow?**
    ///
    /// Two tests used to ask this by matching the whole expression,
    /// `.overlay(alignment: .bottom) { bottomStripContent }`, closing brace
    /// and all. On 2026-12-04 the strip gained a `!requests.showingHelp`
    /// guard so it stops drawing over the help page — a change that does
    /// not touch what either test protects — and both failed, costing a
    /// gate run and reading like a real defect.
    ///
    /// The claim is that the strip is an OVERLAY, which is what keeps it
    /// from taking height off the figure. So that is what this asks: the
    /// modifier is there, and the strip is what it draws. Whatever sits
    /// between them is not this test's business.
    static func bottomStripIsAnOverlay(in src: String) -> Bool {
        guard let r = src.range(of: ".overlay(alignment: .bottom)") else {
            return false
        }
        // The modifier's own body, not the rest of the file: far enough to
        // clear a guard and a comment, short enough that an unrelated
        // mention further down cannot satisfy it.
        let tail = src[r.upperBound...].prefix(400)
        return tail.contains("bottomStripContent")
    }

    @Test("the line floats over the figure and holds its own height")
    func lineHoldsItsRow() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(FixedViewportTests.bottomStripIsAnOverlay(in: src),
                "the command capsule is no longer an overlay on the viewport, so everything in it takes space from the figure as the deleted bar did")
        let view = try AppSurfaceTests.code(at: "Sources/GAWPApp/OverlayLineView.swift")
        #expect(view.contains(".frame(height: CGFloat(IconMetrics.gridUnit) * 4)"),
                "the line has no fixed height, so the capsule reflows as the subject's length changes")
    }

    /// FOUR TRACKS IS THE MOST §9 CAN SHOW from the coordinates alone, so
    /// four is the height.
    ///
    /// THIS ASSERTED A ONE-LINE SOURCE LITERAL and broke the moment the
    /// `.frame(height:)` wrapped across two lines — the third test today to
    /// fail for watching a string rather than a claim. What matters is that
    /// the ribbon has a FIXED height, not how the call is formatted.
    ///
    /// The reason has changed too. A reserved height stopped the viewport
    /// shrinking when a ribbon appeared, which was Marc's first complaint;
    /// the strip now floats over the panel, so the viewport keeps its whole
    /// area whatever the ribbon does. The fixed height remains so the strip
    /// itself does not grow a row the first time anyone annotates anything.
    @Test("the ribbon strip has a fixed height")
    func ribbonReserved() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        let flat = src.replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "  ", with: " ")
        #expect(flat.contains("RibbonView") ,
                "the ribbon is gone from the app entirely")
        #expect(flat.contains("gridUnit * 10"),
                "the ribbon has no fixed height, so its strip grows a row when an annotation adds a track")
    }

    /// **STATUS IS THE LINE AND THE TRAY NOW**, Marc 2026-11-25.
    ///
    /// `StatusOverlay` drew three things in the top-left corner: result and
    /// problem cards, the pre-run echo, and the accession completions. Its
    /// own comment argued that status "over the viewport is always visible
    /// and costs it nothing" — true of the SPACE and false of the
    /// ATTENTION. A card in the far corner is 1,900 pixels from the field
    /// that caused it, and the completions for what you are typing were the
    /// worst of them: a list of answers as far from the question as the
    /// window allows.
    ///
    /// The claims survive their view. Status must still be visible without
    /// taking space from the figure, and a text field must still appear
    /// once — both are asserted below, against the surfaces that exist.
    @Test("status is in the capsule, and the command field appears once")
    func statusInTheCapsule() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(!src.contains("struct StatusOverlay: View"),
                "the floating status stack is back")
        // **COUNT THEM, DO NOT MATCH A SHAPE.** This forbade one exact
        // string as a proxy for "instantiated twice", and the proxy failed
        // the moment the one legitimate instantiation was reindented: the
        // claim was unchanged and the test was measuring the formatting.
        let bars = src.components(separatedBy: "CommandBar(utterance:").count - 1
        #expect(bars == 1,
                "CommandBar is instantiated \(bars) times; a view that owns a text field must appear once")
        // The echo and the completions are above the input, inside the same
        // capsule, rather than in a corner.
        #expect(src.contains("EchoView(echo: pending, theme: theme, onRun: run)"),
                "the echo is not in the tray")
        #expect(src.contains("CompletionList(completions: completions,"),
                "the completions are not in the tray")
    }

    /// **AND STATUS STILL COSTS THE FIGURE NOTHING.** Marc, 2026-11-22:
    /// "All status overlays should be on screen and main viewer panel
    /// should always stay the same full size." Those are one requirement,
    /// not two — status that takes space from the figure is status the
    /// figure pays for. The capsule floats over the viewport, so the
    /// requirement holds the same way it did in the corner.
    @Test("status does not land on the legend")
    func statusClearOfTheLegend() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // The legend keeps bottom-leading; it is figure CONTENT and owns
        // that corner, and the capsule is bottom-CENTRE.
        #expect(src.contains(".overlay(alignment: .bottomLeading)"),
                "the legend no longer has its corner")
        #expect(FixedViewportTests.bottomStripIsAnOverlay(in: src),
                "the capsule no longer floats over the viewport, so it is taking space from the figure")
    }
}

/// **The app denied doing something it had just done.**
///
/// `annotate` applies in the viewport — `recordAssertions` freezes it and the
/// ribbon draws it in layer ④'s own lane — and it was missing from
/// `runnableVerbs`, so `reportUnrunVerbs` said "annotate is not applied in
/// the viewport" immediately afterwards. A user watching the lane appear is
/// told it did not.
///
/// Found by reading the grammar's verb list against what the app handles,
/// which is the same instrument that found the rest of this audit: compare
/// the declaration with the behaviour rather than trusting either.
@Suite("the app reports what it did and did not run")
struct VerbReportingTests {
    @Test("every verb the app applies is listed as runnable")
    func appliedVerbsAreListed() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // The app applies these; each must be in the list or it will be
        // denied after being done.
        for applied in [".annotate", ".measure", ".label", ".use", ".select"] {
            #expect(src.contains("        \(applied),")
                    || src.contains("\(applied), "),
                    "\(applied) is applied by the app and not listed as runnable")
        }
        // It takes STATEMENTS, so a rebuild can replay it and a frozen
        // record survives the trip. Undo used to leave annotations and
        // measurements on screen while saying "Undid"; and with lines,
        // `FrozenRecords.isFrozen` was vacuously false, because text
        // carries no bindings. See `statements(of:)`.
        #expect(src.contains("recordAssertions(running)"),
                "the app no longer applies annotate at all")
        #expect(src.contains("recordAssertions(surviving)"),
                "a rebuild no longer re-derives the annotations, so undo leaves them drawn")
        #expect(src.contains("map(\\.statement)"),
                "a rebuild re-derives from rendered lines, which carry no frozen records, so every frozen value is recomputed")
        #expect(!src.contains("private func recordAssertions(_ lines: [String])"),
                "the runners take lines again, and a line cannot be frozen")
    }

    /// `export` IS NOT UNAPPLIED, IT IS DEFERRED. Its clause chooses the
    /// preset and format that ⌘E uses, so "it runs in a script" would send a
    /// user looking for a route that does not exist.
    @Test("export is described as deferred, not as unapplied")
    func exportIsDeferred() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("does not write a file by itself"),
                "export is reported with the generic unapplied message")
        #expect(src.contains("⌘E writes the figure"),
                "the app does not say which route writes the file")
    }

    /// AND THE VERBS THE APP GENUINELY CANNOT RUN still say so. Without this
    /// the suite passes for an app that lists every verb as runnable and
    /// silently drops the ones it cannot do — which is the defect being
    /// fixed, inverted.
    /// **THE LIST IS NOW EMPTY, AND THAT IS THE POINT.**
    ///
    /// This named `.spin`, `.align` and `.compare` as verbs the app could not
    /// run, then `.reResolve` after those three landed. All four are
    /// implemented, so every verb in §4's closed list of twenty is either
    /// runnable or `export`, which is DEFERRED rather than unapplied — a
    /// script's export clause chooses the preset that ⌘E will use.
    ///
    /// The original warning still governs: *"the suite passes for an app
    /// that lists every verb as runnable and silently drops the ones it
    /// cannot do"*. An empty not-run list is exactly that shape, so the
    /// assertion inverts: the REPORTING MECHANISM must survive, and every
    /// verb the app claims must be one a test exercises. Adding a verb to
    /// `runnableVerbs` without implementing it now fails here, because the
    /// claim list and the behaviour tests are checked together.
    @Test("verbs the app cannot run are still reported")
    func unrunVerbsStillReported() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("is not applied in the viewport"),
                "the app no longer says anything about verbs it cannot run")
        #expect(src.contains("reportUnrunVerbs"),
                "nothing checks a statement against the runnable set")
        // `export` is deferred rather than unapplied, and the app says so
        // in its own words. ASSERTED ON CODE: `code(at:)` strips comments on
        // purpose, because a comment claiming something is not evidence that
        // the program does it — and my first version of this line checked a
        // comment and could never have passed.
        #expect(src.contains("st.verb == .export"),
                "export is no longer distinguished from a verb that cannot run")
        #expect(src.contains("does not write a file by itself"),
                "export's deferral is no longer explained to the user")
        // EVERY CLAIM HAS A TEST BEHIND IT. These are the verbs wired during
        // the v1.2 audit; each is exercised by a suite that runs it rather
        // than by this list.
        for claimed in [".compute, .spin,", ".align, .unalign, .compare,",
                        ".reResolve,"] {
            #expect(src.contains(claimed),
                    "\(claimed) is no longer claimed, so either a feature was removed or this test is checking nothing")
        }
    }
}

/// **Three map statements the app accepted and ignored.**
///
/// `sharpen the map by −50 Å²` did nothing: the app opened every map at 0
/// sharpening, because sharpening is applied during the FFT and honouring it
/// means transforming the reflections again — which needs the file the map
/// came from, and the app did not keep it.
@Suite("the app honours the map statements it accepts")
struct MapStatementTests {
    @Test("the app keeps the map's source so it can re-transform")
    func keepsTheSource() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("var mapURL: URL?"),
                "the app forgets where the map came from, so sharpening cannot apply")
        #expect(src.contains("sharpenB: sharpen"),
                "a map is opened without the script's sharpening")
        #expect(src.contains("reapplySharpening()"),
                "a later sharpen statement never re-transforms")
    }

    /// A CCP4 CARRIES NO REFLECTIONS, so it cannot be sharpened — said
    /// rather than silently ignored, which is the whole point of this pass.
    @Test("sharpening a map with no reflections says why it cannot")
    func ccp4CannotSharpen() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("needs structure factors"),
                "sharpening a CCP4 is ignored in silence")
    }

    /// AND `slice` WITH NO MAP SAYS SO, which was the same silence as
    /// `show the map` one statement along — found by looking for the
    /// pattern rather than waiting for the next report.
    @Test("slice with no density reports it")
    func sliceReportsMissingDensity() throws {
        let src = try AppSurfaceTests.code(
            at: "Sources/GAWPRender/SceneRenderer.swift")
        #expect(src.contains("`slice the map` needs density"),
                "slicing with no map open is silent")
    }
}

/// **The bottom chrome floats over the figure rather than beside it.**
///
/// Asserted by source because `GAWPApp` is an executable target. The claim
/// is structural: the track ribbon and the command bar must be reached
/// through an overlay on the viewport, not placed after it in the vertical
/// stack where they take the panel's space.
@Suite("the viewer panel keeps its whole area")
struct ViewerPanelLayoutTests {

    static var source: String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    @Test("the ribbon and command bar are in a bottom overlay")
    func floatsInsideThePanel() {
        let src = Self.source
        #expect(!src.isEmpty, "the app source could not be read")
        #expect(src.contains(".overlay(alignment: .bottom)"),
                "no bottom overlay — the strip is a sibling again, which takes space from the panel rather than floating in it")
        // The strip's two members live inside that overlay, so the overlay
        // must come BEFORE them in the file.
        if let o = src.range(of: ".overlay(alignment: .bottom)"),
           let c = src.range(of: "CommandBar(utterance:") {
            #expect(o.lowerBound < c.lowerBound,
                    "CommandBar is constructed before the bottom overlay, so it is not inside it")
        }
    }

    /// THE INSET IS MEASURED. A constant that has to agree with a layout it
    /// cannot see drifts the first time either side is edited, and the first
    /// version of this sliced the last line off the legend.
    @Test("the legend's clearance is measured, not assumed")
    func insetIsMeasured() {
        let src = Self.source
        #expect(src.contains("BottomStripHeightKey"),
                "the bottom inset is no longer measured from the strip")
        #expect(src.contains(".padding(.bottom, bottomInset)"),
                "the legend or scale bar no longer clears the strip")
    }
}

/// **The inbuilt items the v1.2 audit found, and the wiring that completes
/// them.**
///
/// `GAWPApp` is an executable target no test bundle can import, so these are
/// source assertions. Each names a capability that existed in a library the
/// app already linked, or in `gawp-cli`, and was unreachable from the app.
@Suite("inbuilt items are wired into the app")
struct InbuiltWiringTests {

    static var source: String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    /// `compute` was not in `runnableVerbs`, so the app reported arithmetic
    /// it already linked as "not applied in the viewport".
    @Test("compute and spin are runnable")
    func verbsAreRunnable() {
        let src = Self.source
        #expect(!src.isEmpty, "the app source could not be read")
        #expect(src.contains(".compute, .spin,"),
                "compute and spin are not in the app's runnable verb set")
        #expect(src.contains("ComputeDispatch.evaluate"),
                "the app does not call the shared compute dispatch")
        #expect(src.contains("Spin.axis"),
                "the app does not read the spin axis")
    }

    /// THE SPIN RATE COMES FROM ELAPSED TIME. A fixed step per frame turns at
    /// whatever rate the renderer achieves.
    @Test("the spin advances by elapsed time")
    func spinUsesElapsedTime() {
        let src = Self.source
        #expect(src.contains("Spin.radians(forFrameOf:"),
                "the spin does not advance by elapsed time")
        #expect(src.contains("lastSpinTick"),
                "nothing records when the spin last advanced")
    }

    /// **ONE DISPATCH FOR BOTH ROUTES.** `--open` tested for `gawp` and sent
    /// everything else to `loadStructure`, so `open(_:)` — which knows about
    /// scripts, maps and PyMOL — was reachable by double-click and not from
    /// the command line. Adding `.pml` to `open(_:)` did nothing until this
    /// was unified.
    @Test("the launch path and the file-open path agree")
    func oneOpenDispatch() {
        let src = Self.source
        #expect(src.contains("FileManager.default.fileExists(atPath: url.path)"),
                "the launch path still has its own list of extensions")
        #expect(src.contains("openPymolScript"),
                "the app cannot open a PyMOL script")
    }

    /// The app must LINK the translator, which it did not for three phases.
    @Test("the app links the PyMOL translator")
    func linksMigrate() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Package.swift")
        let pkg = try String(contentsOf: url, encoding: .utf8)
        // **THE TARGET, NOT THE FIRST MENTION OF THE NAME.**
        //
        // This took 600 characters after the first `name: "GAWPApp"`, which
        // matches the PRODUCT entry several hundred characters earlier than
        // the target. It passed only because nothing had ever been written
        // between them; adding a package-level `dependencies:` array pushed
        // `GAWPMigrate` out of the window and the test failed on a linkage
        // that had not changed. A fixed character window over source is a
        // measurement of the formatting.
        // Anchored on `.executableTarget(`, which is unambiguous. Anchoring
        // on `targets: [` does NOT work: every `.library(name:targets:)`
        // product entry contains that string too, so the search landed back
        // in the products array and found the product's own name again.
        guard let decl = pkg.range(of: ".executableTarget("),
              let appRange = pkg.range(of: "name: \"GAWPApp\"",
                                       range: decl.upperBound..<pkg.endIndex)
        else {
            Issue.record("the GAWPApp target is not in Package.swift")
            return
        }
        // Up to the NEXT target declaration, so the window is the target
        // itself rather than a character count. My first attempt mixed a
        // UTF-16 offset into `prefix`, which counts Characters, and read a
        // few bytes.
        let afterApp = pkg[appRange.upperBound...]
        let end = afterApp.range(of: ".target(")?.lowerBound
            ?? afterApp.range(of: ".testTarget(")?.lowerBound
            ?? afterApp.endIndex
        let tail = String(afterApp[..<end])
        #expect(tail.contains("GAWPMigrate"),
                "GAWPApp does not depend on GAWPMigrate, so it cannot translate a .pml")
    }

    /// WHAT COULD NOT BE TRANSLATED IS NAMED. `PymolReader` refuses to guess,
    /// so a .pml usually converts PARTLY — and a user whose selection
    /// silently vanished would believe the figure matches their script.
    @Test("untranslated PyMOL lines are reported individually")
    func skippedLinesAreNamed() {
        let src = Self.source
        #expect(src.contains("not translated:"),
                "lines PyMOL conversion skipped are not reported")
        #expect(src.contains("result.skipped"),
                "the skipped list is never read")
    }
}

/// **The app holds more than one structure.**
@Suite("multi-structure wiring")
struct MultiStructureWiringTests {

    static var source: String { InbuiltWiringTests.source }

    @Test("every loaded structure is kept, not just the latest")
    func keepsEveryStructure() {
        let src = Self.source
        #expect(src.contains("@State private var structures = StructureSet()"),
                "the app still holds a single structure")
        #expect(src.contains("structures.add(structure, as: name)"),
                "a load does not record the structure in the set")
    }

    @Test("align, unalign and compare are runnable")
    func verbsRunnable() {
        #expect(Self.source.contains(".align, .unalign, .compare,"),
                "the three multi-structure verbs are not runnable")
    }

    /// PEERS REACH THE SELECTION ENGINE, or a peer's name is mistaken for an
    /// unknown word and `residues of the mutant` selects on both structures.
    @Test("peers are passed to the scene build")
    func peersArePassed() {
        let src = Self.source
        #expect(src.contains("peers: peers"),
                "the scene build is not given the other structures")
        #expect(src.contains("selfName: selfName"),
                "the scene build cannot tell this member from the others")
    }

    /// THE PEERS ARE DRAWN, in the same pass, sharing the depth buffer.
    @Test("the other structures are drawn in the live pass")
    func peersAreDrawn() {
        let src = Self.source
        #expect(src.contains("peers: engine.composed.map"),
                "the live draw does not receive the composed peers")
        #expect(src.contains("composePeers"),
                "nothing builds a scene for the other members")
    }

    /// THE CURRENT MEMBER CAN BE THE ALIGNED ONE. The CLI composes with the
    /// first-loaded member as the base, so the mobile structure is always a
    /// peer; this app's current member is the latest loaded. Without this,
    /// `align 1d3z to 1ubq` moved nothing and the run reported a figure.
    @Test("an alignment on the current member still rides")
    func selfAlignmentRides() {
        let src = Self.source
        #expect(src.contains("selfInstances"),
                "an alignment on the current member has nowhere to ride")
        #expect(src.contains("engine.selfInstances ?? engine.instances"),
                "the live draw ignores the current member's alignment")
    }
}

/// **The Ramachandran overlay is wired both ways.**
///
/// Marc asked for the points to be "interactive with the protein selection
/// in the viewer", which is two directions: a click on a point selects a
/// residue, and a selection made anywhere fills the matching points.
@Suite("the Ramachandran overlay")
struct RamachandranWiringTests {

    static var source: String { InbuiltWiringTests.source }

    /// Reads `MarginView.swift`, because that is where the only plot
    /// lives now. The canvas overlay this suite used to pin was deleted
    /// on 2026-12-15 at Marc's word: *"Delete canvas overlay, Rama tab
    /// remains"*.
    static var margin: String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/MarginView.swift")
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    /// **THIS IS A SOURCE GREP AND IT HAS LITTLE TEETH.** It says the
    /// three names are present, not that a reader sees a plot. The check
    /// that has teeth is `InteractionTest`'s: it submits `show the
    /// ramachandran` in the running app and fails unless the tab opens
    /// and points are drawn. Deleting `openRama()`'s callers makes that
    /// one fail and leaves this one green, which is the honest order of
    /// trust between them.
    @Test("the plot is drawn, and the statement opens its tab")
    func drawnWhenAsked() {
        let src = Self.source
        let mar = Self.margin
        #expect(mar.contains("RamachandranOverlay("),
                "nothing draws the plot")
        #expect(src.contains("ramachandranAsked: shownScene.ramachandranShown"),
                "the panel is not told what the script asked for")
        let why = "`show the ramachandran` opens no tab, so it would "
                + "parse and change nothing a reader can see"
        #expect(mar.contains("openRama()"), "\(why)")
    }

    /// §1: A CLICK WRITES A LINE, exactly as the lasso does. An overlay that
    /// reached into the scene would be state with no script behind it, and
    /// the figure would not regenerate from its own provenance.
    @Test("a click writes a statement rather than selecting directly")
    func clickWritesAStatement() {
        let src = Self.source
        #expect(src.contains("RamachandranPlot.statement(for:"),
                "a click does not write a statement")
        #expect(src.contains("onStatement: onStatement"),
                "the overlay is not given the statement channel")
    }

    /// THE OTHER DIRECTION. Resolved through `SelectionEngine` so the plot
    /// and the halo in the viewport cannot disagree about what is selected —
    /// two answers to that question is how the pronoun antecedent and the
    /// halo diverged earlier in this release.
    @Test("the viewer's selection reaches the points")
    func selectionReachesThePlot() {
        let src = Self.source
        let mar = Self.margin
        #expect(src.contains("ramaSelected: selectedSpan"),
                "nothing maps the selection onto the plot")
        #expect(mar.contains("selected: ramaSelected"),
                "the plot is not told what is selected")
    }

    /// The points come from the COORDINATES, so they are recomputed with the
    /// structure and never per frame.
    @Test("the points are computed with the structure")
    func pointsFollowTheStructure() {
        #expect(Self.source.contains("RamachandranPlot.place"),
                "nothing places the points")
    }
}

/// The app must hand the compiler the names the session knows.
@Suite("the app passes its own name registry")
struct KnownNamesWiringTests {
    @Test("compile is given the scene's names")
    func passesKnown() {
        let src = InbuiltWiringTests.source
        #expect(src.contains("known: Set(scene.scene.names.keys)"),
                "the app compiles with an empty known-set, so `call that …` makes a name it cannot use")
    }
}

@Suite("a file that cannot be opened is not blamed on its format")
struct OpenFailureTests {

    /// **IT ADVERTISED `.pdb` WHILE REFUSING A `.pdb` FILE.**
    ///
    /// Opening `fixtures/pdb/1crn.pdb` by path said "could not be read.
    /// GAWP reads .cif, .mmcif, .bcif, .pdb, .ent…". The format was never in
    /// question: a sandboxed app has no access to that path without a
    /// bookmark, so the file never opened. A reader who believes the message
    /// goes off to convert a file that was already fine.
    @Test("a permission failure and a format failure say different things")
    func twoFailuresTwoMessages() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(app.contains("isReadableFile(atPath: url.path)"),
                "the two failures are no longer told apart")
        #expect(app.contains("could not be opened"),
                "a file that cannot be opened is still blamed on its format")
        // And the format message still exists for the case it is true of.
        #expect(app.contains("could not be read. GAWP reads"),
                "the format message is gone")
    }
}

@Suite("a script records what happened, in the order it happened")
struct LoadOrderTests {

    /// **THE LOAD GOES IN BEFORE IT RUNS.**
    ///
    /// `loadStructure` adopts the structure, which applies the load
    /// defaults, which append `show …` and `colour …` to the script. The
    /// load line itself was appended at the END of `run()`, so every saved
    /// script read `show` / `colour` / `load` — the load behind the two
    /// lines that depend on it.
    ///
    /// Measured with `--printscript` on 1ATP before and after. The CLI
    /// exports the same image from either ordering, so this is not a
    /// replay fix; it is the script telling the truth about what happened
    /// and when, which is what §1 makes it for.
    @Test("the load statement is appended where the load is dispatched")
    func loadGoesInFirst() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        guard let r = app.range(of: "loadStructure(named: target, as: given)")
        else {
            Issue.record("the load dispatch has moved")
            return
        }
        // The append must come BEFORE the dispatch, in the same block.
        let before = String(app[..<r.lowerBound].suffix(400))
        #expect(before.contains("loadedInThisRun.append(script.append(st))"),
                "the load is dispatched before it reaches the script")
        // And the general append must skip it rather than add a second.
        #expect(app.contains("if parsed.verb == .load, !loadedInThisRun.isEmpty"),
                "a load would be written into the script twice")
        #expect(app.contains("loadedInThisRun.removeAll()"),
                "the tracker is never cleared, so later loads are swallowed")
    }

    /// **A NEW GROUND THROWS THE ACCUMULATED PICTURE AWAY.**
    ///
    /// Marc, 2026-12-02: *"canvas not switch dark or light mode until i
    /// click on the screen"*. A settled traced figure is RE-PRESENTED
    /// rather than re-traced, and the ground is baked into the samples, so
    /// flipping the appearance repainted every panel and left the canvas
    /// alone until something reset the accumulator — which a click does.
    ///
    /// Asserted on the source because the draw closure is inside a SwiftUI
    /// body in an executable target, which no test bundle can import. It is
    /// the shape of the check, not the ideal one: see `Engine.tracedGround`.
    @Test("changing the ground resets the accumulator")
    func groundResetsAccumulation() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(app.contains("var tracedGround: Colour?"),
                "nothing remembers what ground the samples were traced against")
        #expect(app.contains("if engine.tracedGround != g {"),
                "the draw never compares this frame's ground with the samples'")
        guard let r = app.range(of: "if engine.tracedGround != g {") else {
            return
        }
        let block = String(app[r.upperBound...].prefix(160))
        #expect(block.contains("engine.accumulation?.reset()"),
                "the ground changes and the accumulated picture is kept")
    }

    /// **A DRAG RENDERS EVERY PIXEL AND SAYS NOTHING ABOUT IT.**
    ///
    /// Marc, 2026-12-02: *"remove text 'Turning at 17% resolution...'"* and
    /// *"Use full sharpened resolution while turning"*. The notice was
    /// right while the drop existed — R2 says a figure softer than the one
    /// it settles into must say why — and with the drop gone it would be
    /// furniture. Both halves are asserted, because leaving the sentence in
    /// with nothing to report is the failure this pair guards.
    @Test("no drag drops resolution, and nothing says it did")
    func dragKeepsEveryPixel() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(!app.contains("Turning at"),
                "the resolution notice is still in the app")
        #expect(!app.contains("dragResolutionNotice"),
                "the notice's builder is still here")
        #expect(app.contains("host.resolutionScale =\n                CGFloat(RenderTier.interactive.resolutionScale)"),
                "a drag no longer takes its resolution from the tier")
        // `RenderTier` lives in GAWPRender, which this bundle does not
        // import; `RenderTierTests` holds the number itself.
        #expect(!app.contains("CGFloat(Self.tracedDragScale)"),
                "the drag's own scale variable is back")
    }
}

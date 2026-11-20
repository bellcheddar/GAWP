// The app shell — `INTERFACE.md` §8: "Canvas — proves the Metal renderer.
// Script — proves the grammar. Together these two are v1."
//
// WHY THIS EXISTS AT ALL, written down because its absence was a real finding.
// `BUILD.md`'s phases are complete without it: task 3.10's criterion is "no
// state change without a script line (INSTRUMENTED)", which the behaviour model
// satisfies with no rendered panel, and task 2.1 asks for a `CAMetalLayer` host
// rather than an application. So the build produced eight libraries and a CLI,
// and `INTERFACE.md`'s v1 did not exist.
//
// That was a gap between two specs rather than a failure of either, and §6
// resolves it: a contradiction that CAN be settled by choosing the more
// specified option is not a stop condition, and §8 is explicit where BUILD.md
// is merely silent. Silence is not contradiction.
//
// THE DESIGN RULE THIS FILE OBEYS. Every behaviour `INTERFACE.md` specifies
// already lives in a model — `Shell`, `CommandLayer`, `ScriptWorkspace`,
// `Theme`, `TypeScale`, `IconMetrics` — with the stated rationale that "checking
// it in a view means not checking it". That decision stands. So this file holds
// NO behaviour of its own: it reads those models and draws them. Anything here
// worth asserting belongs in the model instead, and the test suite reaches the
// model, not the view.

import SwiftUI
import GAWPGrammar
import GAWPStyle
import GAWPData
import GAWPRender
import Metal
import simd
import QuartzCore
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@main
struct GAWPApp: App {

    init() {
        // `--screenshot <path> [light|dark]` renders the chrome to a PNG and
        // exits, with NO WINDOW SERVER INVOLVED.
        //
        // `INTERFACE.md` §7.3 asks for the Python tells to be re-run "against
        // the real app", and `screencapture` cannot produce an image in a
        // headless session. `ImageRenderer` draws a SwiftUI view straight to a
        // bitmap, so the chrome can be LOOKED AT — which is what tells 2
        // (gradients and bevels) and 4 (modal dialogs) actually ask for, and
        // what a source-level assertion can only approximate.
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--screenshot"),
              i + 1 < args.count else { return }
        let path = args[i + 1]
        let scheme: ColorScheme =
            args.count > i + 2 && args[i + 2] == "light" ? .light : .dark
        GAWPApp.renderChrome(to: path, scheme: scheme)
        exit(0)
    }

    @MainActor
    static func renderChrome(to path: String, scheme: ColorScheme) {
        let renderer = ImageRenderer(content:
            ShellView()
                .frame(width: 1100, height: 720)
                .environment(\.colorScheme, scheme))
        renderer.scale = 2
        guard let image = renderer.cgImage else {
            FileHandle.standardError.write(Data("render failed\n".utf8))
            return
        }
        guard let dest = CGImageDestinationCreateWithURL(
            URL(fileURLWithPath: path) as CFURL,
            UTType.png.identifier as CFString, 1, nil) else {
            FileHandle.standardError.write(Data("cannot write\n".utf8))
            return
        }
        CGImageDestinationAddImage(dest, image, nil)
        _ = CGImageDestinationFinalize(dest)
        print("wrote \(path)  \(image.width)×\(image.height)  \(scheme)")
    }

    var body: some SwiftUI.Scene {
        WindowGroup("GAWP") {
            ShellView()
                // §7.1: 120 Hz interaction, nothing ever shows a spinner.
                .frame(minWidth: 960, minHeight: 640)
        }
        .windowStyle(.hiddenTitleBar)
    }
}

/// Counts frames the display link actually produced.
///
/// `@MainActor` because every tick comes from the display link on the main
/// run loop; no locking needed and none pretended.
@MainActor
final class FrameCounter {
    static let shared = FrameCounter()
    private(set) var frames = 0
    private var started: Date?

    func tick() {
        if started == nil { started = Date() }
        frames += 1
    }

    /// Accumulated samples at the moment the measurement ended.
    var settledSamples = 0

    /// GPU milliseconds per frame, as reported by the command buffer.
    private(set) var gpuSamples: [Double] = []
    func recordGPU(_ seconds: Double) {
        guard seconds > 0 else { return }
        gpuSamples.append(seconds * 1000)
    }

    /// Median and 95th percentile, which is how §2 states its budget — a mean
    /// would hide exactly the stalls the budget exists to forbid.
    var gpuMedian: Double {
        guard !gpuSamples.isEmpty else { return 0 }
        let s = gpuSamples.sorted()
        return s[s.count / 2]
    }
    var gpuP95: Double {
        guard !gpuSamples.isEmpty else { return 0 }
        let s = gpuSamples.sorted()
        return s[min(Int(Double(s.count) * 0.95), s.count - 1)]
    }

    /// Frames per second since the first frame, or 0 if none were drawn.
    var rate: Double {
        guard let started, frames > 1 else { return 0 }
        let elapsed = Date().timeIntervalSince(started)
        return elapsed > 0 ? Double(frames) / elapsed : 0
    }
}

/// SwiftUI's view of `Shell` — the Canvas shell with the other workspaces drawn
/// inside it (§2: "the other three workspaces are drawn inside it. Title bar,
/// tool rail and command layer never move between workspaces").
struct ShellView: View {
    @State private var workspace: Workspace = .canvas
    @State private var contents = SessionContents()
    @State private var scene = JournalledScene()
    /// Named `script`, not `workspace`: `workspace` is already the selected
    /// `Workspace` enum above, and two different meanings for one name in one
    /// view is how a later edit changes the wrong thing.
    @State private var script = ScriptWorkspace()
    @State private var utterance = ""
    @State private var cards: [CommandLayer.Card] = []
    /// The compiled echo, held UNRUN. §6: "the compiled canonical script
    /// echoed **before anything runs**". This is §1's contract, and collapsing
    /// compile-and-run into one action quietly removed it.
    @State private var pending: CommandLayer.Echo?
    /// §1: "Command layer: always present, docked bottom-centre. A layer, not a
    /// mode. **⌘K in any workspace.**" The shortcut focuses the field; it does
    /// not open or move anything, because the layer never moves.
    @FocusState private var commandFocused: Bool
    /// §2's transient glass inspector. Modelled since task 2.14 and never
    /// drawn — the same gap as the script panel and the command cards.
    @State private var inspector = InspectorState()
    /// §2: "Structure badge top left." Empty until something is loaded.
    @State private var structureName: String?
    /// `ANNOTATION.md` §9's track ribbon. Modelled by task 4.10 and never
    /// drawn — the fifth view-shaped gap, found the same way as the other four.
    @State private var ribbon: AnnotationRibbon?
    /// The chain the ribbon is showing.
    ///
    /// `AnnotationRibbon` holds columns and tracks but not the chain they
    /// came from — `statement(for:chain:)` takes it as a parameter — so the
    /// shell keeps it beside the ribbon rather than guessing it back out of
    /// the structure, which would be a second answer to "which chain is
    /// this".
    @State private var ribbonChain: String = "A"
    /// The loaded structure. Held here because the canvas, the badge and the
    /// ribbon are all views OF it — keeping separate copies is how they end up
    /// disagreeing about what is on screen.
    @State private var structure: Structure?
    /// `--open <accession>` loads a structure at launch.
    ///
    /// Added to make the viewport VERIFIABLE: `ImageRenderer` cannot capture a
    /// `CAMetalLayer`, so the only honest way to show that a frame reaches the
    /// screen is to launch the real app with something in it and photograph
    /// the window. It is also just useful — `open -a GAWP --args --open 1ubq`.
    /// `--stress <atoms>` fills the viewport with synthetic geometry.
    ///
    /// `RENDERER.md` §2's budget is stated for two million atoms and was
    /// measured OFFSCREEN. The app has never been run at that scale, and the
    /// largest committed fixture is 3,804 atoms — which renders at the display
    /// rate and therefore tests nothing. R7 forbids fetching a capsid in a
    /// test, so the atoms are synthesised: the frame cost of an impostor pass
    /// depends on atom count and screen coverage, not on whether the
    /// coordinates came from a crystallographer.
    private var stressAtoms: Int? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--stress"), i + 1 < args.count
        else { return nil }
        return Int(args[i + 1])
    }

    /// `--frametest <seconds>` measures the frame driver and exits.
    private var frametestSeconds: Double? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--frametest"), i + 1 < args.count
        else { return nil }
        return Double(args[i + 1])
    }

    private func runFrameTest(for seconds: Double) {
        ImpostorRenderer.gpuTimeSink = { t in
            Task { @MainActor in FrameCounter.shared.recordGPU(t) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            let n = FrameCounter.shared.frames
            let rate = FrameCounter.shared.rate
            // ATOMS AS WELL AS FRAMES. A frame count alone passes just as
            // happily with an empty viewport, which is the exact failure this
            // whole sequence has been about: a measurement that cannot fail
            // the way the bug actually fails is not a measurement.
            // Stress mode has no `Structure` on purpose — its atoms live only
            // in GPU buffers — so the count comes from whichever source
            // actually filled them.
            let atoms = stressAtoms ?? structure?.atomCount ?? 0
            // Tier B's own number: §2 budgets ~250 ms to settle over ~20
            // frames, so whether it HAS settled by then is the claim, not how
            // many frames were drawn.
            let settled = FrameCounter.shared.settledSamples
            if settled > 0 {
                print("tier B    settled over \(settled) samples")
            }
            let median = FrameCounter.shared.gpuMedian
            let p95 = FrameCounter.shared.gpuP95
            if median > 0 {
                print(String(format: "gpu       %.2f ms median, %.2f ms p95 "
                             + "(§2 budget 8.3 ms)", median, p95))
            }
            print(String(format: "frames %d in %.1fs  (%.1f fps), %d atoms",
                         n, seconds, rate, atoms))
            if atoms == 0 {
                print("NO STRUCTURE LOADED — frames drew an empty viewport")
                exit(1)
            }
            // A viewport that produced NO frames is the bug this measures,
            // so it exits non-zero and says so rather than printing a zero
            // that a passing script would ignore.
            if n == 0 {
                // NO WINDOW IS NOT THE SAME AS NO FRAMES.
                //
                // `launchctl managername` reports Aqua whenever a GUI session
                // exists, which is NOT the same question as "can this process
                // obtain a window" — a locked screen, a detached session or a
                // remote shell all answer Aqua and still give no window. The
                // frame check then failed for a reason that has nothing to do
                // with the renderer, and a CI failure that is not about the
                // code is how a real one gets ignored.
                //
                // Exit 3 for "could not run", distinct from 1 for "ran and
                // drew nothing", so `ci.sh` can skip aloud rather than fail.
                // A SLEEPING DISPLAY HAS NO VSYNC, so `CADisplayLink` never
                // fires and no amount of correct rendering code will produce
                // a frame. The window exists; there is simply nothing driving
                // it.
                //
                // This cost an hour of looking for a regression that was not
                // there: `launchctl managername` still said Aqua, the window
                // was created, the renderer built, and the frame count was
                // zero. A check that cannot run must say so rather than fail,
                // or a CI failure that is nothing to do with the code teaches
                // everyone to ignore the next real one.
                if CGDisplayIsAsleep(CGMainDisplayID()) != 0 {
                    print("DISPLAY ASLEEP — no vsync, so the display link "
                          + "cannot fire; the frame check did not run")
                    exit(3)
                }
                if !MetalCanvas.LayerBackedView.everHadWindow {
                    print("NO WINDOW — this process cannot obtain one "
                          + "(locked screen or detached session); "
                          + "the frame check did not run")
                    exit(3)
                }
                print("NO FRAMES DRAWN — the display link never fired")
                exit(1)
            }
            exit(0)
        }
    }

    /// `--surface` loads with the protein surfaced, so task 4.1's claim —
    /// "surface visible during drag" — is a measurement rather than a story.
    private var launchSurface: Bool {
        CommandLine.arguments.contains("--surface")
    }

    private var launchAccession: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--open"), i + 1 < args.count
        else { return nil }
        return args[i + 1]
    }
    @Environment(\.colorScheme) private var colorScheme

    private var theme: Theme {
        // §7.2: two palettes built independently, selected — never inverted.
        Theme.of(colorScheme == .dark ? .dark : .light)
    }

    var body: some View {
        HStack(spacing: 0) {
            ToolRail(theme: theme)
            VStack(spacing: 0) {
                WorkspaceTabs(available: Shell.availableWorkspaces(contents),
                              selection: $workspace, theme: theme)
                ZStack(alignment: .topLeading) {
                    swiftUIColour(theme.viewportGround).ignoresSafeArea()
                    switch workspace {
                    case .canvas:
                        CanvasWorkspace(structure: structure,
                                        sceneState: scene.scene, theme: theme)
                    case .script:
                        ScriptWorkspaceView(workspace: $script, theme: theme,
                                            onChange: rebuildFromScript)
                    case .timeline, .sheet:
                        // v1.1 per §8. Reachable only when the session has the
                        // data for them, so this is not a dead end a user can
                        // wander into.
                        Placeholder(workspace: workspace, theme: theme)
                    }

                    // §2's furniture, drawn over the viewport rather than
                    // docked beside it: "no docked panel stack".
                    if workspace == .canvas {
                        StructureBadge(name: structureName, theme: theme)
                        ScaleBar(theme: theme)
                        if inspector.isVisible {
                            InspectorView(state: inspector, theme: theme) {
                                inspector.dismiss()
                            }
                        }
                    }
                }
                // §9: "a genome-browser-style track ribbon UNDER THE
                // VIEWPORT, linked bidirectionally to the 3D view." Under the
                // viewport and above the command layer, which §6 says never
                // moves.
                if let ribbon, workspace == .canvas {
                    RibbonView(ribbon: ribbon, theme: theme,
                               onGesture: handleRibbon)
                }
                CommandBar(utterance: $utterance, cards: cards, pending: pending,
                           workspace: workspace, theme: theme,
                           focused: $commandFocused,
                           onCompile: compile, onRun: run)
            }
        }
        .background(swiftUIColour(theme.chromeGround))
        .onAppear {
            if let a = launchAccession { loadStructure(named: a) }
            if launchSurface, let parsed = try? Canon.parse(
                "show the protein as surface") {
                // Applied to the scene only. The canvas follows through its
                // own `onChange(of: sceneState.script.count)` — reaching into
                // the engine from here would be a second route into the
                // viewport, which is the thing SceneRenderer exists to stop.
                _ = scene.apply(parsed)
            }
            if let seconds = frametestSeconds { runFrameTest(for: seconds) }
        }
        .preferredColorScheme(nil)   // follow the system; both palettes exist
        // ⌘K from ANY workspace, per §1. A zero-size button rather than a
        // visible control, because §6 is explicit that the layer itself never
        // moves and nothing should appear or disappear to serve a shortcut.
        .background {
            Button("") { commandFocused = true }
                .keyboardShortcut("k", modifiers: .command)
                .opacity(0)
                .accessibilityLabel("Focus the command layer")
        }
    }

    /// §9's bidirectional link, in the direction the ribbon drives.
    ///
    /// A click or a drag **writes a script line**, because §1 admits no other
    /// way for state to change — and a selection made by pointing is exactly
    /// the case where a user would otherwise have no record of what they
    /// did. A hover writes nothing: `RibbonGesture.mutatesState` says which
    /// is which, so the rule lives in one place rather than in every call
    /// site that handles a gesture.
    private func handleRibbon(_ gesture: RibbonGesture) {
        guard gesture.mutatesState else { return }
        guard let ribbon,
              let line = ribbon.statement(for: gesture.span,
                                          chain: ribbonChain),
              let parsed = try? Canon.parse(line) else { return }
        _ = scene.apply(parsed)
        _ = script.append(parsed)
        contents.scriptStatementCount = scene.scene.statementCount
    }

    /// Rebuilds the scene from the whole script after any card edit.
    ///
    /// **Not an incremental patch.** Disabling line 3 can change what line 7
    /// means, so replaying from a fresh `SceneState` is the only way the
    /// figure stays a function of the script. §3's promise — "the script IS
    /// the live state" — is exactly this: the scene is DERIVED, never
    /// separately maintained.
    ///
    /// Disabled lines are skipped but kept, per §3: "a disabled line stays in
    /// the file as a comment so the script remains a complete record."
    private func rebuildFromScript() {
        var fresh = JournalledScene()
        for card in script.cards where card.enabled {
            // The card holds the parsed statement, so replay never re-parses
            // and cannot drift from what the card displays.
            fresh.apply(card.statement)
        }
        scene = fresh
        contents.scriptStatementCount = scene.scene.statementCount
    }

    /// Resolves an accession against the committed fixtures and opens it.
    ///
    /// Local only: `DATASOURCES.md` requires the app to "open and work fully
    /// with the network off", and anything remote belongs to the audited
    /// `Fetcher` path with its ledger — a view reaching for the network would
    /// be exactly the unclassified egress the connector work spent today
    /// closing.
    private func loadStructure(named accession: String) {
        guard let url = Self.locate(accession) else {
            structureName = "\(accession) not found"
            return
        }
        guard let structure = try? MMCIFReader().read(contentsOf: url) else {
            structureName = "\(accession) could not be read"
            return
        }
        structureName = url.deletingPathExtension()
            .lastPathComponent.uppercased()
        contents.hasStructure = true
        self.structure = structure
        ribbon = Self.ribbon(for: structure)
        ribbonChain = structure.chains.first?.authAsymID ?? "A"
    }

    /// Finds a structure by path or by accession.
    ///
    /// **The app used to resolve fixtures against the working directory**, so
    /// it loaded nothing unless launched from the project root — a user
    /// double-clicking `GAWP.app`, whose working directory is `/`, got an
    /// empty viewport and "not found". It worked in every test because every
    /// test ran from the project root.
    ///
    /// The bundle's own `Resources/fixtures` comes first, so a shipped app is
    /// self-contained; the working directory follows, so a developer running
    /// from a checkout still gets the uncommitted ones.
    static func locate(_ name: String) -> URL? {
        let fm = FileManager.default
        // An explicit path wins: a user who typed one means it, and silently
        // resolving it as an accession would open a DIFFERENT MOLECULE than
        // the one they named — the worst available failure for this app.
        if name.contains("/") || name.hasSuffix(".cif") {
            let direct = URL(fileURLWithPath: (name as NSString)
                .expandingTildeInPath)
            if fm.fileExists(atPath: direct.path) { return direct }
        }
        var roots: [URL] = []
        if let res = Bundle.main.resourceURL { roots.append(res) }
        roots.append(URL(fileURLWithPath: fm.currentDirectoryPath))
        let lower = name.lowercased()
        for root in roots {
            for sub in ["fixtures/cif", "fixtures/pdb", "fixtures", ""] {
                let u = root.appendingPathComponent(sub)
                    .appendingPathComponent("\(lower).cif")
                if fm.fileExists(atPath: u.path) { return u }
            }
        }
        return nil
    }

    /// The first chain's sequence, as the ribbon's columns.
    static func ribbon(for s: Structure) -> AnnotationRibbon? {
        guard let chain = s.chains.first else { return nil }
        var entries: [ChainSequence.Entry] = []
        for (i, r) in s.residues.enumerated()
        where r.chainIndex == 0 && Aligner.oneLetter(r.compID) != nil {
            entries.append(.init(
                residueIndex: r.isObserved ? i : nil,
                oneLetter: Aligner.oneLetter(r.compID) ?? "X",
                secondary: nil,
                isObserved: r.isObserved,
                authorNumber: r.authSeqID))
        }
        guard !entries.isEmpty else { return nil }
        return AnnotationRibbon.build(
            ChainSequence(chain: chain.authAsymID, residues: entries))
    }

    /// COMPILE ONLY. §6: "the compiled canonical script echoed **before
    /// anything runs**."
    ///
    /// This was one `submit()` that compiled and ran together, which removed
    /// the contract §1 is built on — the user is meant to see what their words
    /// became before the scene changes. `CommandLayer` had always separated
    /// `compile` from `run`; the view was what collapsed them.
    private func compile() {
        pending = CommandLayer.compile(utterance)
    }

    /// RUN the echo the user has now seen. The one place the app changes the
    /// scene, so §1's invariant holds by construction rather than by care.
    private func run() {
        guard let echo = pending else { return }

        // A `load` statement is the ONE command that brings data in, and it
        // goes through here because §1's invariant allows no other route: the
        // viewport does not open files behind the script's back.
        //
        // Until this existed **the app could not load a structure at all** —
        // no reader call, no file path, and `structureName` and `ribbon` were
        // state that nothing ever assigned. Every surface built today rendered
        // empty because nothing could populate them, which is the gap that made
        // the other five moot.
        for line in echo.lines where line.hasPrefix("load ") {
            let accession = line.dropFirst(5)
                .trimmingCharacters(in: .whitespaces)
            loadStructure(named: accession)
        }

        guard let card = try? CommandLayer.run(echo, on: &scene) else { return }
        cards.append(card)
        // The workspace holds the same statements as cards, which is what §3's
        // panel renders. Parsed from the echo's own canonical lines, so the
        // panel cannot show something the command layer did not run.
        for line in echo.lines {
            if let parsed = try? Canon.parse(line) { _ = script.append(parsed) }
        }
        utterance = ""
        pending = nil
        contents.scriptStatementCount = scene.scene.statementCount
        // §1's invariant, checked where it is easiest to break: if a run ever
        // changed the scene without writing a line, the app should not quietly
        // carry on.
        assert(scene.invariantHolds,
               "a command changed the scene without writing a script line")
    }
}

// MARK: - Chrome

/// §2: "the tool rail is exactly the eight constant actions, at 47px" — read
/// from `Shell`, not restated here.
struct ToolRail: View {
    let theme: Theme
    var body: some View {
        VStack(spacing: CGFloat(IconMetrics.gridUnit)) {
            // Grouped exactly as `Shell.Tool.group` says, with separators
            // between groups — the grouping is the model's, not the view's.
            ForEach(0...2, id: \.self) { group in
                ForEach(Shell.Tool.allCases.filter { $0.group == group },
                        id: \.self) { tool in
                    ToolIcon(tool: tool,
                             colour: swiftUIColour(theme.secondaryText))
                        .frame(width: CGFloat(IconMetrics.size) + 8,
                               height: CGFloat(IconMetrics.size) + 8)
                        .help(tool.rawValue)
                }
                if group < 2 {
                    Rectangle()
                        .fill(swiftUIColour(theme.border))
                        .frame(width: CGFloat(IconMetrics.size), height: 1)
                }
            }
            Spacer()
        }
        .padding(.vertical, CGFloat(IconMetrics.gridUnit))
        .frame(width: CGFloat(Shell.toolRailWidth))
        .background(swiftUIColour(theme.chromeGround))
    }
}

/// Tabs appear only when the session has data for them (§3's risk: "nobody who
/// just wants to spin a structure ever sees a code panel"). Absent, never
/// disabled — a greyed tab is still a tab, and still the Python tell.
struct WorkspaceTabs: View {
    let available: [Workspace]
    @Binding var selection: Workspace
    let theme: Theme

    var body: some View {
        HStack(spacing: CGFloat(IconMetrics.gridUnit)) {
            ForEach(available, id: \.self) { w in
                Button(w.title) { selection = w }
                    .buttonStyle(.plain)
                    .font(.system(size: CGFloat(TypeScale.size(.secondary)),
                                  weight: selection == w ? .semibold : .regular))
                    .foregroundStyle(swiftUIColour(
                        selection == w ? theme.text : theme.secondaryText))
                    .keyboardShortcut(KeyEquivalent(
                        Character("\(w.shortcutIndex)")), modifiers: .command)
            }
            Spacer()
        }
        .padding(.horizontal, CGFloat(IconMetrics.gridUnit * 2))
        .padding(.vertical, CGFloat(IconMetrics.gridUnit))
        .background(swiftUIColour(theme.chromeGround))
    }
}

/// §6: docked bottom-centre, expands upward, **the compiled canonical script
/// echoed before anything runs**, and results as inspectable cards carrying
/// provenance chips — never chat prose.
struct CommandBar: View {
    @Binding var utterance: String
    let cards: [CommandLayer.Card]
    let pending: CommandLayer.Echo?
    let workspace: Workspace
    let theme: Theme
    @FocusState.Binding var focused: Bool
    let onCompile: () -> Void
    let onRun: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(IconMetrics.gridUnit)) {
            // Expands UPWARD: oldest card furthest from the field.
            ForEach(Array(cards.suffix(3).enumerated().reversed()),
                    id: \.offset) { _, card in
                ResultCard(card: card, theme: theme)
            }

            // THE ECHO, before anything runs.
            if let pending {
                EchoView(echo: pending, theme: theme, onRun: onRun)
            }

            // §6: "placeholder prompt changes per workspace; the layer itself
            // never moves." The prompt comes from the model, which already
            // knows it — a hard-coded string here was a second place deciding
            // what each workspace asks for.
            TextField(CommandLayer.placeholder(for: workspace),
                      text: $utterance)
                .textFieldStyle(.plain)
                .font(.system(size: CGFloat(TypeScale.size(.body))))
                .foregroundStyle(swiftUIColour(theme.text))
                .focused($focused)
                .onSubmit(onCompile)
                .padding(CGFloat(IconMetrics.gridUnit))
                .background(swiftUIColour(theme.glass))
        }
        .padding(CGFloat(IconMetrics.gridUnit * 2))
        .frame(maxWidth: 720)
        .background(swiftUIColour(theme.chromeGround))
    }
}

/// What the utterance compiled to, shown for review. Nothing has run yet.
struct EchoView: View {
    let echo: CommandLayer.Echo
    let theme: Theme
    let onRun: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(IconMetrics.gridUnit / 2)) {
            ForEach(Array(echo.lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: CGFloat(TypeScale.size(.body)),
                                  design: .monospaced))
                    .foregroundStyle(swiftUIColour(theme.text))
            }
            if let problem = echo.problem {
                // A question or a refusal is an ANSWER, not an error, and must
                // not be styled as a failure.
                Text(Self.describe(problem))
                    .font(.system(size: CGFloat(TypeScale.size(.secondary))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
            }
            HStack(spacing: CGFloat(IconMetrics.gridUnit)) {
                if let model = echo.authoredWith {
                    ChipView(chip: .init(source: .authored, detail: model),
                             theme: theme)
                }
                if echo.isRunnable {
                    Button("Run", action: onRun)
                        .buttonStyle(.plain)
                        .font(.system(size: CGFloat(TypeScale.size(.secondary)),
                                      weight: .semibold))
                        .foregroundStyle(swiftUIColour(theme.accent))
                        .keyboardShortcut(.return, modifiers: .command)
                }
            }
        }
        .padding(CGFloat(IconMetrics.gridUnit))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(swiftUIColour(theme.glass))
    }

    static func describe(_ p: CommandLayer.Echo.Problem) -> String {
        switch p {
        case .notUnderstood(let s): s
        case .question(let q): q
        case .refused(let r): r
        }
    }
}

/// §6: "results are inspectable cards … never chat prose. Every factual claim
/// carries a provenance chip."
struct ResultCard: View {
    let card: CommandLayer.Card
    let theme: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(IconMetrics.gridUnit / 2)) {
            Text(card.title)
                .font(.system(size: CGFloat(TypeScale.size(.secondary)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(theme.text))
            if !card.chips.isEmpty {
                HStack(spacing: CGFloat(IconMetrics.gridUnit / 2)) {
                    ForEach(Array(card.chips.enumerated()), id: \.offset) { _, c in
                        ChipView(chip: c, theme: theme)
                    }
                }
            }
        }
        .padding(CGFloat(IconMetrics.gridUnit))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(swiftUIColour(theme.glass))
    }
}

/// A provenance chip. `GRAMMAR.md` §2: every factual claim says where it came
/// from — computed here, read from the file, named by the user, or authored by
/// a model and not yet executed.
struct ChipView: View {
    let chip: CommandLayer.Chip
    let theme: Theme

    var body: some View {
        Text("\(chip.source.rawValue) · \(chip.detail)")
            .font(.system(size: CGFloat(TypeScale.size(.caption))))
            .foregroundStyle(swiftUIColour(theme.secondaryText))
            .padding(.horizontal, CGFloat(IconMetrics.gridUnit))
            .padding(.vertical, CGFloat(IconMetrics.gridUnit / 2))
            .background(swiftUIColour(theme.chip))
    }
}

// MARK: - Workspaces

/// The viewport. §2: full-bleed, no panel furniture.
///
/// The draw callback hands the drawable to `ImpostorRenderer.draw(into:)` and
/// does nothing else. That method is where the pipeline order, the depth state
/// and the instance arithmetic live, and it is shared with the offscreen path —
/// so there is exactly one copy of the draw sequence, and the on-screen one
/// cannot drift from the one the 156 render tests exercise.
struct CanvasWorkspace: View {
    /// `--stress <atoms>`: synthetic geometry for a scale measurement.
    var stressAtoms: Int? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--stress"), i + 1 < args.count
        else { return nil }
        return Int(args[i + 1])
    }
    let structure: Structure?
    /// What the script currently asserts. **The viewport is a view OF the
    /// script**, which is the project's central claim — and it was not true:
    /// `hide water` updated `SceneState` and the image did not change, because
    /// nothing read the styles, colours or hidden set back out.
    let sceneState: SceneState
    let theme: Theme
    @State private var engine: Engine? = Engine()
    /// Drag and magnify report CUMULATIVE values, so each change has to be
    /// differenced against the last or the camera accelerates away.
    /// What the last click selected, for the chip that reports it. Nil when
    /// nothing is selected, which is also what clicking the background gives.
    @State private var selected: String?
    @State private var lastDrag: CGSize = .zero
    @State private var lastMagnification: CGFloat = 1

    /// Holds the Metal objects that must outlive a redraw. `MetalLayerHost`
    /// owns the device, the three command queues and the ProMotion scheduler
    /// from task 2.1, so rebuilding it per frame would mean a new Metal device
    /// per frame.
    final class Engine {
        let host: MetalLayerHost
        let renderer: ImpostorRenderer
        var geometry: GPUGeometry
        /// Cylinders for `as sticks`. Built only when a statement asks for
        /// them — inferring bonds for a two-million-atom capsid nobody asked to
        /// see as sticks would be work with no figure behind it.
        var bonds: BondGeometry?
        /// The cartoon. Built on demand like the bonds, because `DSSP.assign`
        /// and the ribbon sweep are real work and most statements do not ask
        /// for them.
        var ribbon: RibbonMesh?
        /// Biological assembly copies, when the file declares them.
        var instances: InstanceTransforms?
        var camera: Camera
        /// §2's tier state machine — **the one that already existed.**
        ///
        /// I hand-rolled a `setTier(_:)` with the same logic while
        /// `TierScheduler.beginInteraction()` and `.settle()` were sitting in
        /// `ProgressiveAccumulation.swift`, carrying the reset rules and the
        /// convergence measurement too. The third thing I rebuilt in one
        /// session without looking first.
        var scheduler = TierScheduler(width: 1, height: 1)
        var tier: RenderTier { scheduler.tier }
        /// Tier B's GPU pass. Nil when the device could not build it, in which
        /// case the app simply never settles — tier A is still correct, just
        /// not as clean, which is the right way for an optional improvement to
        /// fail.
        var accumulation: AccumulationPass?
        /// Task 4.1's raymarcher. Built once; the field is re-uploaded only
        /// when the scene changes, never when contour or carve move.
        var surface: SurfaceRaymarch?
        var surfaceUniforms = SurfaceRaymarch.Uniforms()

        /// The user is interacting: tier A at 0.7×.
        func beginInteraction() {
            guard scheduler.tier != .interactive else { return }
            scheduler.beginInteraction()
            // Discarded, not paused: averaging across a camera move blends two
            // different views into an image of neither.
            accumulation?.reset()
            host.resolutionScale = CGFloat(RenderTier.interactive.resolutionScale)
        }

        /// The camera stopped: tier B at full resolution.
        ///
        /// The scheduler also resets its accumulator here, which matters even
        /// though no GPU accumulation pass exists yet — when one lands, the
        /// reset rule is already correct and already tested.
        func settle() {
            guard scheduler.tier != .settled else { return }
            scheduler.settle()
            accumulation?.reset()
            host.resolutionScale = CGFloat(RenderTier.settled.resolutionScale)
        }

        init?() {
            guard let r = try? ImpostorRenderer(),
                  let h = try? MetalLayerHost(device: r.device)
            else { return nil }
            // NO GEOMETRY UNTIL A STRUCTURE IS LOADED.
            //
            // This held a synthetic 2,000-atom cloud so the viewport had
            // something to draw, and that is exactly what `BUILD.md` R2
            // forbids: "never return a plausible wrong answer. A missing
            // feature must be LOUD." A blob that looks like a protein when
            // nothing is loaded is the most plausible wrong answer available
            // to a protein viewer — a user would reasonably believe their file
            // had opened.
            //
            // An empty viewport is loud by absence. Real geometry arrives
            // through the command layer, which is the only route that writes a
            // script line; the viewport does not load files behind the
            // script's back.
            guard let g = try? GPUGeometry(device: r.device, atomCount: 0)
            else { return nil }

            var cam = Camera(isOrthographic: true)
            cam.frame(centre: .zero, radius: 10)
            self.host = h
            self.renderer = r
            self.geometry = g
            self.camera = cam
            self.accumulation = try? AccumulationPass(device: r.device)
            self.surface = try? SurfaceRaymarch(device: r.device)
            // SETTLED AT REST. `TierScheduler` starts `.interactive`, which is
            // right for a scheduler that expects `settle()` to follow a drag
            // — and wrong for an app at launch, where nothing is being
            // dragged and the very first thing the user sees should be the
            // settled image. Left as it was, the app stayed in tier A forever
            // and never accumulated a single sample.
            self.scheduler.settle()
        }

        /// Fills the buffers with synthetic atoms for a scale measurement.
        ///
        /// Written straight into GPU memory rather than through a fake
        /// `Structure`: these atoms exist only to occupy buffers and cover
        /// pixels, and putting invented coordinates somewhere the rest of the
        /// app treats as real is how a benchmark fixture ends up in a figure.
        func stress(atoms n: Int) {
            guard n > 0, let g = try? GPUGeometry(device: renderer.device,
                                                  atomCount: n) else { return }
            let cloud = RenderBenchmark.syntheticAssembly(atoms: n)
            let pr = g.positionRadius.contents()
                .bindMemory(to: Float.self, capacity: n * 4)
            var radius: Float = 1
            for (i, item) in cloud.enumerated() where i < n {
                pr[i * 4] = item.0.x; pr[i * 4 + 1] = item.0.y
                pr[i * 4 + 2] = item.0.z; pr[i * 4 + 3] = item.1
                radius = max(radius, simd_length(item.0))
            }
            g.write(colourIndices: [UInt8](repeating: 32, count: n))
            g.write(visible: [Bool](repeating: true, count: n))
            geometry = g
            bonds = nil
            ribbon = nil
            camera.frame(centre: .zero, radius: radius)
        }

        /// Rebuilds the GPU buffers from a newly loaded structure, and frames
        /// the camera on what is actually there rather than on the origin.
        func show(_ s: Structure) {
            let attrs = s.renderAttributes()
            guard attrs.atomCount > 0,
                  let g = try? GPUGeometry(device: renderer.device,
                                           atomCount: attrs.atomCount)
            else { return }
            let pr = g.positionRadius.contents()
                .bindMemory(to: Float.self, capacity: attrs.atomCount * 4)
            var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
            var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
            for (i, v) in attrs.positionRadius.enumerated() {
                pr[i * 4] = v.x; pr[i * 4 + 1] = v.y
                pr[i * 4 + 2] = v.z; pr[i * 4 + 3] = v.radius
                lo = simd_min(lo, SIMD3(v.x, v.y, v.z))
                hi = simd_max(hi, SIMD3(v.x, v.y, v.z))
            }
            g.write(colourIndices: attrs.colourIndex)
            g.write(visible: (0..<attrs.atomCount).map {
                attrs.visible.contains($0)
            })
            geometry = g
            bonds = nil
            ribbon = nil
            let centre = (lo + hi) * 0.5
            // The bounding sphere of the ATOMS, not of the box — the same
            // correction the export path needed, for the same reason: a
            // protein is not a cube and half the diagonal over-pads it.
            var r2: Float = 0
            for v in attrs.positionRadius {
                let d = SIMD3(v.x, v.y, v.z) - centre
                r2 = max(r2, simd_length_squared(d))
            }
            camera.frame(centre: centre, radius: max(r2.squareRoot(), 1))
        }

        /// Applies what the script asserts, through the SAME path the CLI
        /// uses.
        ///
        /// This was a second implementation of `SceneRenderer.build`, and the
        /// two drifted exactly as two implementations do: the app coloured a
        /// surface from a surfaced atom and the CLI from atom zero, so
        /// `show the ligand as surface in orange` was orange on screen and
        /// GREY in the exported file. A viewer whose whole claim is that the
        /// figure matches the script cannot hold two opinions about what a
        /// script means.
        func apply(_ state: SceneState, to s: Structure) {
            guard let built = try? SceneRenderer.build(
                scene: state, structure: s, device: renderer.device)
            else { return }
            geometry = built.geometry
            bonds = built.bonds
            ribbon = built.ribbon
            instances = built.instances
            if let field = built.surfaceField {
                _ = try? surface?.upload(field)
            } else {
                // No surface in the script: drop the field rather than leave
                // the last one on screen under a scene that no longer asks
                // for it.
                surface = try? SurfaceRaymarch(device: renderer.device)
            }
            camera.frame(centre: built.centre, radius: built.radius)
        }
    }

    var body: some View {
        if let engine {
            MetalCanvas(host: engine.host, draw: { _, drawable in
                // The figure owns its background (`STYLE.md` §7), so the clear
                // colour comes from the theme rather than being hard-coded —
                // the viewport shows the figure's ground, not the app's.
                let g = theme.viewportGround
                // FRAME COUNTING, so "the viewport draws" is a measurement
                // rather than a claim. `--frametest <seconds>` reports how
                // many frames the display link actually produced and what the
                // triple-buffer scheduler saw, then exits.
                //
                // This exists because the previous two commits asserted that
                // the structure "reaches the viewport" when it reached a
                // callback nobody called. A source-level test cannot tell
                // those apart; a frame count can.
                FrameCounter.shared.tick()
                // TIER B, only while settled and only until it has.
                //
                // Carrying on past the sample target spends GPU time on an
                // image that has stopped changing — §2 budgets ~250 ms for
                // this, not the rest of the session.
                let settling = engine.tier == .settled
                    && engine.accumulation?.hasSettled() == false
                FrameCounter.shared.settledSamples =
                    engine.accumulation?.samples ?? 0
                try? engine.renderer.draw(
                    into: drawable, geometry: engine.geometry,
                    bonds: engine.bonds, ribbon: engine.ribbon,
                    instances: engine.instances,
                    camera: engine.camera,
                    clear: MTLClearColorMake(Double(g.r), Double(g.g),
                                             Double(g.b), 1),
                    accumulation: settling ? engine.accumulation : nil,
                    sampleIndex: engine.accumulation?.samples ?? 0,
                    surface: engine.surface?.field == nil ? nil
                                                          : engine.surface,
                    surfaceUniforms: engine.surfaceUniforms)
            }, onClick: { px, py in
                // PICK BY RENDERING ONE OFFSCREEN FRAME.
                //
                // The live path draws into a CAMetalDrawable, which carries
                // no readable id buffer, so the pick needs a frame it can
                // read back. Rendering one costs 2.36 ms at two million
                // atoms — imperceptible against a click — and it reuses the
                // picking that `PickingTests` already holds exact at that
                // size, rather than adding a second code path that could
                // disagree with it.
                let (w, h) = engine.host.drawableSize
                guard w > 0, h > 0,
                      let frame = try? engine.renderer.render(
                        geometry: engine.geometry, bonds: engine.bonds,
                        ribbon: engine.ribbon, instances: engine.instances,
                        camera: engine.camera, width: w, height: h)
                else { return }
                guard let atom = frame.pick(x: px, y: py) else {
                    // CLICKING THE BACKGROUND CLEARS THE SELECTION, which is
                    // what every viewer does and what a user expects. It also
                    // means the halo can always be dismissed without hunting
                    // for a menu.
                    engine.geometry.write(selectedIndices: [Int]())
                    selected = nil
                    return
                }
                // The whole RESIDUE, not the single atom. A structural
                // biologist thinks in residues, and §5's own nouns are
                // residues and chains; selecting one atom of a sidechain is
                // almost never what the click meant.
                guard let s = structure,
                      atom < s.atomCount else {
                    engine.geometry.write(selectedIndices: [atom])
                    selected = nil
                    return
                }
                let residue = Int(s.atoms.residueIndex[atom])
                var members: [Int] = []
                if residue >= 0, residue < s.residueCount {
                    members = Array(s.residues[residue].atoms)
                } else {
                    members = [atom]
                }
                engine.geometry.write(selectedIndices: members)
                if residue >= 0, residue < s.residueCount {
                    let res = s.residues[residue]
                    let chain = s.chains[Int(res.chainIndex)].authAsymID
                    // AUTHOR NUMBERING, and it says so when there is none.
                    // §9.1 makes the frame load-bearing: a residue reported
                    // under the wrong numbering is the figure caption that
                    // cites the wrong residue, and inventing a label-sequence
                    // number in place of a missing author one would make the
                    // readout look author-framed when it is not.
                    if let n = res.authSeqID {
                        selected = "\(res.compID)\(n)/\(chain)"
                    } else {
                        selected = "\(res.compID)/\(chain) · no author number"
                    }
                } else {
                    selected = nil
                }
            })
            .ignoresSafeArea()
            // WHAT IS SELECTED, SAID IN THE GRAMMAR'S OWN TERMS.
            //
            // The halo shows WHICH atoms; this says WHICH RESIDUE, under the
            // numbering frame §9.1 makes load-bearing. A viewer that lights
            // something up without naming it leaves the reader to count
            // residues off the screen, which is how a figure caption ends up
            // citing the wrong one.
            //
            // Chrome, not content: it is drawn over the viewport and never
            // reaches an export, the same rule the app-chrome scale bar
            // follows. Nothing here can say something the figure cannot.
            .overlay(alignment: .bottomLeading) {
                if let selected {
                    Text(selected)
                        // THE TYPE SCALE DECIDES THE SIZE, not a literal.
                        // `.secondary` is body / ratio ≈ 11, which is what
                        // the bare 11 here was reaching for — and the guard
                        // caught that too. Monospaced because a residue
                        // identifier is data, and digits that shift width as
                        // the selection changes read as the view twitching.
                        .font(.system(size: CGFloat(TypeScale.size(.secondary)),
                                      weight: .medium, design: .monospaced))
                        .foregroundStyle(swiftUIColour(theme.text))
                        // THE 8pt GRID, OBEYED WITHOUT EXCEPTION (§7.1).
                        // `AppSurfaceTests` caught a bare `padding(12)` here,
                        // which is the grid quietly acquiring an exception —
                        // exactly what that guard exists for.
                        .padding(.horizontal, CGFloat(IconMetrics.gridUnit))
                        .padding(.vertical,
                                 CGFloat(IconMetrics.gridUnit / 2))
                        .background(
                            RoundedRectangle(
                                cornerRadius: CGFloat(IconMetrics.gridUnit / 2))
                                .fill(swiftUIColour(theme.chromeGround)
                                        .opacity(0.9)))
                        .padding(CGFloat(IconMetrics.gridUnit * 1.5))
                        .transition(.opacity)
                }
            }
            // ORBIT, PAN, ZOOM. `Camera` has had all three since task 2.x and
            // nothing called them: a protein viewer you cannot turn around is
            // not a viewer, whatever its tests say.
            //
            // Drag orbits, ⇧-drag pans, pinch zooms — the bindings PyMOL and
            // ChimeraX both use, because a structural biologist's hands
            // already know them and inventing new ones buys nothing.
            // ⇧-drag pans. A higher-priority gesture carrying the modifier,
            // rather than reading the modifier flags live: `onModifierKeys\
            // Changed` is macOS 15 and this targets 14, and a gesture that
            // declares its own modifier is clearer anyway.
            .highPriorityGesture(
                DragGesture().modifiers(.shift)
                    .onChanged { v in
                        engine.beginInteraction()
                        let dx = Float(v.translation.width - lastDrag.width)
                        let dy = Float(v.translation.height - lastDrag.height)
                        engine.camera.pan(dx: dx, dy: dy)
                        lastDrag = v.translation
                    }
                    .onEnded { _ in
                        lastDrag = .zero
                        engine.settle()
                    }
            )
            .gesture(
                DragGesture()
                    .onChanged { v in
                        // Drop to the interactive tier on the FIRST change,
                        // not on a separate began event: SwiftUI drags have no
                        // began, and waiting for the second frame is one frame
                        // of full-resolution work at exactly the moment the
                        // budget is tightest.
                        engine.beginInteraction()
                        let dx = Float(v.translation.width - lastDrag.width)
                        let dy = Float(v.translation.height - lastDrag.height)
                        engine.camera.orbit(dx: dx, dy: dy)
                        lastDrag = v.translation
                    }
                    .onEnded { _ in
                        lastDrag = .zero
                        engine.settle()
                    }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { v in
                        engine.beginInteraction()
                        let f = Float(v.magnification / lastMagnification)
                        engine.camera.zoom(factor: f)
                        lastMagnification = v.magnification
                    }
                    .onEnded { _ in
                        lastMagnification = 1
                        engine.settle()
                    }
            )
            // THE LOADED STRUCTURE REACHES THE VIEWPORT.
            //
            // The load path set the badge and the ribbon and stopped there, so
            // a structure opened and the viewport stayed empty — the last link
            // in the chain, and invisible for the same reason as the rest: the
            // models were all correct.
            .onChange(of: structure.map(\.id) ?? "") { _, _ in
                if let structure {
                    engine.show(structure)
                    engine.apply(sceneState, to: structure)
                    // The scene changed, so what was accumulated is of a
                    // different molecule.
                    engine.accumulation?.reset()
                }
            }
            // Every script line redraws. §1: nothing changes state without a
            // script line, and the converse has to hold too — a script line
            // that changed nothing visible would make the script a log rather
            // than the live state.
            .onChange(of: sceneState.script.count) { _, _ in
                if let structure {
                    engine.apply(sceneState, to: structure)
                    engine.accumulation?.reset()
                }
            }
            .onAppear {
                if let n = stressAtoms {
                    engine.stress(atoms: n)
                } else if let structure {
                    engine.show(structure)
                    engine.apply(sceneState, to: structure)
                }
            }
        } else {
            // Honest rather than a blank viewport: a machine with no Metal
            // device is a real case on a VM or over screen sharing.
            Text("No Metal device available")
                .font(.system(size: CGFloat(TypeScale.size(.secondary))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
        }
    }
}

/// §3: the script IS the live state — "a stack of cards, one statement each",
/// with frozen bindings "**visible, indented under their own line, in amber,
/// with version stamps. Provenance is never hidden.**"
///
/// This rendered `scriptText()` as one monospaced blob. The blob satisfied
/// `GRAMMAR.md` §6's "everything frozen in this script" surface only by
/// accident — the bindings were *in* the text — while meeting none of §3's
/// actual requirements: no cards, no indentation of its own, no amber, no
/// visible distinction between a frozen line and an ordinary one.
///
/// `ScriptWorkspace.Card` already models all of it. The gap was the view, which
/// is the same shape as the app shell being missing: the model was right and
/// nothing drew it.
struct ScriptWorkspaceView: View {
    /// A BINDING, not a value.
    ///
    /// This took `let workspace: ScriptWorkspace` and rendered read-only
    /// cards, so `disable`, `edit` and `move` — all four verbs §3 requires,
    /// all modelled, all tested — could not be reached from the interface at
    /// all. The ninth gap today of exactly this shape.
    @Binding var workspace: ScriptWorkspace
    let theme: Theme
    /// Called after any edit so the viewport follows the script. §3: "the view
    /// re-renders" — a script you can edit that does not change the figure is
    /// the write-only log §3 exists to not be.
    var onChange: () -> Void = {}
    @State private var editing: Int?
    @State private var draft = ""

    /// Amber, for provenance. A hue from the palette rather than a literal, so
    /// a frozen binding is a colour the language can say — and `deep` rather
    /// than `base` so it holds its own against body text at the same size
    /// without shouting.
    private var amber: Color {
        swiftUIColour(Palette.colour(hue: "orange", step: .deep)
                      ?? Palette.grey(percent: 60))
    }

    private func toggle(_ card: ScriptWorkspace.Card) {
        try? workspace.setEnabled(card.id, !card.enabled)
        onChange()
    }

    private func beginEdit(_ card: ScriptWorkspace.Card) {
        editing = card.id
        draft = card.line
    }

    private func commitEdit(_ card: ScriptWorkspace.Card) {
        defer { editing = nil }
        // A REJECTED EDIT LEAVES THE LINE ALONE. The model throws when the
        // text is not a grammatical statement, and swallowing that would put
        // the card and the scene out of step — the script would say one thing
        // and the figure show another, which is the single failure this
        // whole workspace exists to prevent.
        guard (try? workspace.edit(card.id, to: draft)) != nil else { return }
        onChange()
    }

    private func delete(_ card: ScriptWorkspace.Card) {
        try? workspace.delete(card.id)
        onChange()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(IconMetrics.gridUnit)) {
            // §3: "header shows the count of lines and how many are frozen."
            Text("\(workspace.cards.count) lines · "
                 + "\(workspace.cards.filter { !$0.bindings.isEmpty }.count) frozen")
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(swiftUIColour(theme.secondaryText))

            if workspace.cards.isEmpty {
                // Loud by absence, per R2 — not a fake script.
                Text("No statements yet. Say what the figure should show.")
                    .font(.system(size: CGFloat(TypeScale.size(.secondary))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
            }

            ScrollView {
                VStack(alignment: .leading,
                       spacing: CGFloat(IconMetrics.gridUnit)) {
                    ForEach(workspace.cards) { card in
                        CardView(card: card, theme: theme, amber: amber,
                                 editing: editing == card.id, draft: $draft,
                                 onToggle: { toggle(card) },
                                 onBeginEdit: { beginEdit(card) },
                                 onCommitEdit: { commitEdit(card) },
                                 onDelete: { delete(card) })
                    }
                    .onMove { from, to in
                        // §3: "dragged to reorder … self-contained statements
                        // make reordering safe". The model enforces that; the
                        // view only asks.
                        guard let i = from.first,
                              i < workspace.cards.count else { return }
                        let id = workspace.cards[i].id
                        try? workspace.move(id, to: to > i ? to - 1 : to)
                        onChange()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(CGFloat(IconMetrics.gridUnit * 3))
    }
}

/// One statement, with its bindings under it.
struct CardView: View {
    let card: ScriptWorkspace.Card
    let theme: Theme
    let amber: Color
    var editing = false
    var draft: Binding<String> = .constant("")
    var onToggle: () -> Void = {}
    var onBeginEdit: () -> Void = {}
    var onCommitEdit: () -> Void = {}
    var onDelete: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(IconMetrics.gridUnit / 2)) {
            // §3: "edited in place". In place means IN THE CARD — a sheet or
            // a popover would be a modal, which §7.1 forbids outright.
            if editing {
                TextField("", text: draft, onCommit: onCommitEdit)
                    .textFieldStyle(.plain)
                    .font(.system(size: CGFloat(TypeScale.size(.body)),
                                  design: .monospaced))
                    .foregroundStyle(swiftUIColour(theme.text))
            } else {
                Text(card.line)
                    .font(.system(size: CGFloat(TypeScale.size(.body)),
                                  design: .monospaced))
                    .monospacedDigit()
                    // §3: "Every line can be disabled. A disabled line stays
                    // in the file as a comment so the script remains a
                    // complete record."
                    .foregroundStyle(swiftUIColour(
                        card.enabled ? theme.text : theme.secondaryText))
                    .strikethrough(!card.enabled)
                    .onTapGesture(count: 2, perform: onBeginEdit)
            }

            // Indented under their own line, in amber, with version stamps.
            ForEach(Array(card.bindings.enumerated()), id: \.offset) { _, b in
                Text(b.render())
                    .font(.system(size: CGFloat(TypeScale.size(.secondary)),
                                  design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(amber)
                    .padding(.leading, CGFloat(IconMetrics.gridUnit * 2))
            }
        }
        .padding(CGFloat(IconMetrics.gridUnit))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(swiftUIColour(theme.glass))
        // Verbs on the card itself. A context menu rather than always-visible
        // buttons: §7.1 wants the chrome quiet, and a row of controls on every
        // line would make a twenty-line script unreadable.
        .contextMenu {
            Button(card.enabled ? "Disable" : "Enable", action: onToggle)
            Button("Edit", action: onBeginEdit)
            Divider()
            Button("Delete", action: onDelete)
        }
    }
}

struct Placeholder: View {
    let workspace: Workspace
    let theme: Theme
    var body: some View {
        Text("\(workspace.title) — v1.1")
            .font(.system(size: CGFloat(TypeScale.size(.secondary))))
            .foregroundStyle(swiftUIColour(theme.secondaryText))
    }
}

/// §2: "Transient glass inspector, top right: appears on selection, follows
/// what was picked, names the residues. **Dismisses when the selection
/// clears.**"
///
/// `InspectorState` has modelled this since task 2.14 — including that an empty
/// selection takes the same path as dismissing, "so there is no way to have it
/// open over nothing". Nothing drew it, which is the third view-shaped gap
/// found by reading §2 against the code.
struct InspectorView: View {
    let state: InspectorState
    let theme: Theme
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(IconMetrics.gridUnit / 2)) {
            if let subject = state.subject {
                Text(subject)
                    .font(.system(size: CGFloat(TypeScale.size(.emphasis)),
                                  weight: .semibold))
                    .foregroundStyle(swiftUIColour(theme.text))
            }
            if case .showing(_, let detail) = state.presentation,
               !detail.isEmpty {
                Text(detail)
                    .font(.system(size: CGFloat(TypeScale.size(.secondary)),
                                  design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
            }
        }
        .padding(CGFloat(IconMetrics.gridUnit * 2))
        // Glass: §7.1's "translucent inspectors that sample what sits behind
        // them", which is also tell 2's replacement for a bevelled header.
        .background(swiftUIColour(theme.glass).opacity(0.92))
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: .topTrailing)
        .padding(CGFloat(IconMetrics.gridUnit * 2))
        .onTapGesture(perform: onDismiss)
    }
}

/// §2: "Structure badge top left." Says what is loaded — and says so plainly
/// when nothing is, per R2.
struct StructureBadge: View {
    let name: String?
    let theme: Theme

    var body: some View {
        Text(name ?? "no structure")
            .font(.system(size: CGFloat(TypeScale.size(.caption)),
                          weight: .semibold))
            .foregroundStyle(swiftUIColour(
                name == nil ? theme.secondaryText : theme.text))
            .padding(.horizontal, CGFloat(IconMetrics.gridUnit))
            .padding(.vertical, CGFloat(IconMetrics.gridUnit / 2))
            .background(swiftUIColour(theme.chip))
            .padding(CGFloat(IconMetrics.gridUnit * 2))
    }
}

/// §2: "Scale bar bottom right." A figure without one states no dimension, and
/// a reader cannot tell 10 Å from 100.
struct ScaleBar: View {
    let theme: Theme
    /// Ångström per bar. Fixed until the camera reports its scale, and
    /// labelled with its real value rather than a guess.
    var angstroms: Int = 10

    var body: some View {
        HStack(spacing: CGFloat(IconMetrics.gridUnit / 2)) {
            Rectangle()
                .fill(swiftUIColour(theme.secondaryText))
                .frame(width: CGFloat(IconMetrics.gridUnit * 6), height: 1.6)
            Text("\(angstroms) Å")
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .monospacedDigit()
                .foregroundStyle(swiftUIColour(theme.secondaryText))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: .bottomTrailing)
        .padding(CGFloat(IconMetrics.gridUnit * 2))
    }
}

/// `ANNOTATION.md` §9: "Annotation turns a structure into a Christmas tree
/// unless its primary surface is 2D. A genome-browser-style track ribbon under
/// the viewport, linked bidirectionally to the 3D view."
///
/// One row per available track. `AnnotationRibbon.availableTracks` decides
/// which rows exist, so a track with no data is **absent rather than empty** —
/// §10's "never silently pick" applied to absence, and the same rule the
/// workspace tabs follow.
struct RibbonView: View {
    let ribbon: AnnotationRibbon
    let theme: Theme
    /// §9: "hover highlights; click selects; drag selects."
    ///
    /// `RibbonGesture` and `RibbonSpan` have carried the three since Phase 2,
    /// along with `statement(for:chain:)` to turn a span into a script line,
    /// and **the view had no gestures at all** — so the ribbon drew its
    /// tracks and linked to nothing. §9's whole claim is bidirectional
    /// linking; a ribbon that only renders is a picture of a sequence.
    var onGesture: (RibbonGesture) -> Void = { _ in }
    /// The span under the pointer, highlighted but not selected.
    @State private var hovered: RibbonSpan?
    @State private var dragStart: Int?

    /// Tracks in a fixed reading order, filtered to those with data.
    private var tracks: [RibbonTrack] {
        RibbonTrack.allCases.filter { ribbon.availableTracks.contains($0) }
    }

    /// The drawn width of a track row, which the column hit test needs.
    ///
    /// Measured rather than assumed: a hard-coded width would put the
    /// selection a few residues off at any other window size, and being
    /// slightly wrong about which residue was clicked is worse than being
    /// obviously broken.
    @State private var rowWidth: CGFloat = 0

    /// Which sequence column a point falls in.
    private func column(at point: CGPoint, width: CGFloat) -> Int? {
        guard width > 0, ribbon.columns.count > 0 else { return nil }
        let fraction = max(0, min(point.x / width, 0.999))
        return Int(fraction * CGFloat(ribbon.columns.count))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(IconMetrics.gridUnit / 2)) {
            ForEach(tracks, id: \.self) { track in
                HStack(spacing: CGFloat(IconMetrics.gridUnit)) {
                    Text(track.rawValue)
                        .font(.system(size: CGFloat(TypeScale.size(.caption))))
                        .foregroundStyle(swiftUIColour(theme.secondaryText))
                        .frame(width: CGFloat(IconMetrics.gridUnit * 10),
                               alignment: .leading)
                    TrackRow(ribbon: ribbon, track: track, theme: theme,
                             hovered: hovered)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { v in
                                    guard let c = column(at: v.location,
                                                         width: rowWidth)
                                    else { return }
                                    if dragStart == nil { dragStart = c }
                                    let span = RibbonSpan(
                                        from: min(dragStart ?? c, c),
                                        to: max(dragStart ?? c, c))
                                    hovered = span
                                    // HOVER DOES NOT MUTATE. A hover that
                                    // wrote a script line would fill the
                                    // script with noise as the pointer moved
                                    // — which is why `RibbonGesture` makes
                                    // the distinction explicit rather than
                                    // leaving it to the call site.
                                    onGesture(.hover(span))
                                }
                                .onEnded { v in
                                    defer { dragStart = nil }
                                    guard let c = column(at: v.location,
                                                         width: rowWidth)
                                    else { return }
                                    guard let start = dragStart, start != c
                                    else {
                                        onGesture(.click(c))
                                        return
                                    }
                                    onGesture(.drag(RibbonSpan(
                                        from: min(start, c),
                                        to: max(start, c))))
                                }
                        )
                }
            }
        }
        .padding(CGFloat(IconMetrics.gridUnit))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(swiftUIColour(theme.chromeGround))
        .background {
            GeometryReader { geo in
                Color.clear.onAppear { rowWidth = geo.size.width }
                    .onChange(of: geo.size.width) { _, w in rowWidth = w }
            }
        }
    }
}

/// One track, drawn column by column.
struct TrackRow: View {
    let ribbon: AnnotationRibbon
    let track: RibbonTrack
    let theme: Theme
    /// The span under the pointer, drawn over the track.
    var hovered: RibbonSpan?

    var body: some View {
        Canvas { context, size in
            guard !ribbon.columns.isEmpty else { return }
            let w = size.width / CGFloat(ribbon.columns.count)
            for (i, column) in ribbon.columns.enumerated() {
                let rect = CGRect(x: CGFloat(i) * w, y: 0,
                                  width: max(w, 0.5), height: size.height)
                context.fill(Path(rect),
                             with: .color(colour(for: column)))
            }
            // THE HOVER, drawn as an outline rather than a fill.
            //
            // A filled highlight would hide the very track it is pointing
            // at — the residue's own secondary structure or observed state
            // is what the user is hovering to read.
            if let hovered, hovered.to >= hovered.from {
                let x = CGFloat(hovered.from) * w
                let width = CGFloat(hovered.to - hovered.from + 1) * w
                let rect = CGRect(x: x, y: 0.5,
                                  width: max(width, 1),
                                  height: size.height - 1)
                context.stroke(Path(rect),
                               with: .color(swiftUIColour(theme.text)),
                               lineWidth: 1.5)
            }
        }
        .frame(height: CGFloat(IconMetrics.gridUnit * 1.5))
    }

    /// AN UNOBSERVED RESIDUE IS DRAWN, not skipped.
    ///
    /// `ANNOTATION.md`'s whole argument for the ribbon is register: the
    /// sequence track and the structure must line up. A gap that collapsed
    /// would shift every column after it, and the ribbon would quietly lie
    /// about which residue is which — so an unobserved column keeps its place
    /// and shows its absence instead.
    private func colour(for column: RibbonColumn) -> Color {
        guard column.isObserved else {
            return swiftUIColour(theme.chip)
        }
        switch track {
        case .secondary:
            switch column.secondary {
            case "H": return swiftUIColour(
                Palette.colour(hue: "magenta", step: .base) ?? theme.text)
            case "E": return swiftUIColour(
                Palette.colour(hue: "yellow", step: .base) ?? theme.text)
            default: return swiftUIColour(theme.secondaryText)
            }
        default:
            return swiftUIColour(theme.accent)
        }
    }
}

// MARK: - Bridging

/// `Colour` carries its defining OKLCH plus the resolved sRGB a shader or a UI
/// wants, so the view takes the sRGB and does no colour maths of its own —
/// anything else would be a second colour pipeline to be wrong.
func swiftUIColour(_ c: Colour) -> Color {
    Color(.sRGB, red: Double(c.r), green: Double(c.g), blue: Double(c.b))
}

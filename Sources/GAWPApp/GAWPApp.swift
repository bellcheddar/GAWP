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
import Network
import GAWPGrammar
import GAWPStyle
import GAWPData
import GAWPRender
import GAWPMigrate
import Metal
import simd
import QuartzCore
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// FILES THE USER ASKED FOR, from wherever they asked.
///
/// A menu command, a double-clicked file and a drop all arrive outside the
/// view that has to act on them, so they land here and `ShellView` watches.
///
/// It exists because the Info.plist DECLARED `CFBundleDocumentTypes` for
/// .cif and .pdb while the app had no handler of any kind — no open panel,
/// no delegate, no drop target. Double-clicking a structure launched GAWP to
/// an empty viewport. Declaring a document type the app cannot honour is a
/// false claim made to the operating system, and it is the same failure this
/// project refuses everywhere else: saying more than is true and showing no
/// sign of it.
@MainActor
final class FileRequests: ObservableObject {
    static let shared = FileRequests()
    @Published var toOpen: URL?
    /// Set by ⌘E; cleared by whoever does the export. A flag rather than a
    /// URL because only the canvas knows the camera and geometry to render,
    /// and the save panel must not be raised until there is something to put
    /// in the file.
    @Published var exportRequested = false

    /// **IS THERE A NETWORK?** Marc, 2026-11-29: *"remove the air gap
    /// requirement, network is now required, if the computer is offline this
    /// will be flagged and things that can be computed locally will be
    /// provided"*.
    ///
    /// So the annotation panel needs to know, and needs to know BEFORE it
    /// asks: a panel that shows five sources waiting and then five timeouts
    /// has told the reader nothing for thirty seconds. `NWPathMonitor` is
    /// the system's own answer and costs nothing to watch.
    ///
    /// **OPTIMISTIC UNTIL THE FIRST PATH ARRIVES.** The monitor reports
    /// asynchronously, and starting at `false` would flash "no network"
    /// across the panel on every launch of a machine that has one.
    @Published var networkReachable = true

    private let pathMonitor = NWPathMonitor()

    private init() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in self?.networkReachable = up }
        }
        pathMonitor.start(queue: DispatchQueue(label: "gawp.network.path"))
    }

    /// **THE THREE CHROME TOGGLES**, Fable steps 5 and 6: show or hide the
    /// script (⌥⌘I), show or hide the sequence panel (⌥⌘B), and Focus mode
    /// (⇧⌘F), which is the figure and nothing else.
    ///
    /// Counters rather than booleans. A `CommandMenu` is static and cannot
    /// read the shell's state, so a menu item cannot be a two-way binding;
    /// bumping a counter says "the user asked once more" and the shell
    /// flips its own state on the change. A boolean here would need the
    /// menu to already know the answer, which is how a menu item and the
    /// thing it controls drift apart.
    /// ⌘Z and ⇧⌘Z. Counters for the same reason as the chrome toggles: a
    /// `CommandMenu` is static and cannot read the shell's state, so an item
    /// says "the user asked once more" and the shell does the work.
    @Published var undo = 0
    @Published var redo = 0
    /// Bumped by File ▸ Recover Last Session. A counter and not a flag, for
    /// the same reason `undo` is: two recoveries in a row are two requests.
    @Published var recoverRequested = 0

    @Published var toggleScript = 0
    @Published var toggleSequence = 0
    @Published var toggleFocus = 0
    /// ⌥⌘F: focus the sequence search. A counter, for the same reason.
    @Published var focusSearch = 0
    /// Sequence ▸ Zoom In, Zoom Out, Fit Chain. Fable step 4.
    @Published var zoomIn = 0
    @Published var zoomOut = 0
    @Published var fitChain = 0

    /// **A SENTENCE A MENU ITEM ASKED FOR.**
    ///
    /// §1: the click is a way of TYPING. A menu item does not touch the
    /// scene; it puts the line a user could have written here, and the shell
    /// submits it through the SAME `submit` the command bar uses. So a menu
    /// click appears in the margin, in the script, and in the export, like
    /// anything else — and there is no second, hidden route into the scene,
    /// which is the defect this project keeps finding.
    /// **TURN THE STRUCTURE THE RIGHT WAY UP**, once a database has said
    /// which end is which. Set when the KLIFS or GPCRdb assignment lands;
    /// the canvas owns the camera, and the fetch happens in the shell.
    @Published var reorientRequested: Bool = false

    /// **THE HELP PAGE IS SHOWING.** Marc, 2026-12-03: clicking `help`
    /// replaces the splash with a page of documentation. Here rather than
    /// in the canvas's own state because the splash's link, the canvas's
    /// link and the Help menu all set it.
    ///
    /// **`--helppage` OPENS IT AT LAUNCH, for the same reason `--about`
    /// does, and because of what that reason cost here.** The App Store's
    /// eighth screenshot is the help page, and
    /// `resources/appstore/screenshots/scripts/08-help.gawp` — the file
    /// that is supposed to make it reproducible — was EMPTY. Nothing in
    /// the grammar opens help: it is a menu item and two links, so no
    /// script can reach it, and the picture on the store was taken by hand
    /// while its script sat there claiming otherwise. An empty file is a
    /// worse lie than a missing one, because the directory's whole claim
    /// is that every picture comes from a file you can read.
    @Published var showingHelp: Bool =
        CommandLine.arguments.contains("--helppage")
    /// **THE ABOUT BOX.** Shown over the canvas like the help page rather
    /// than in a window of its own, for the same reason: it is a page the
    /// app draws, and a second window is a second thing to manage.
    ///
    /// **`--about` OPENS IT AT LAUNCH, so it can be LOOKED AT.** Same
    /// reason `--expand` exists for the six-feature panel: a surface that
    /// only a menu click can reach is a surface no screenshot has ever
    /// shown, and every defect found in this app's chrome so far has been
    /// one that only looking found. It sets the same `@Published` the menu
    /// item sets, so what a screenshot photographs is what a click gets.
    @Published var showingAbout: Bool =
        CommandLine.arguments.contains("--about")

    /// **`--recipe N` AND `--fillin N` FIRE THE TWO NEW MECHANISMS AT
    /// LAUNCH, so they can be LOOKED AT.**
    ///
    /// Same argument as `--about` and `--expand` above: a surface only a
    /// menu click can reach is a surface no screenshot has ever shown,
    /// and the menu bar cannot be clicked by a script at all — it is not
    /// in the window. Recipes and fill-ins would otherwise be the two
    /// features in this build that nothing but a human hand could
    /// exercise, which is how `--storeshot --script` came to measure
    /// nothing for weeks.
    ///
    /// They set the same `@Published` the menu items set, so what a
    /// screenshot photographs is what a click gets.
    static func launchIndex(_ flag: String) -> Int? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count,
              let n = Int(args[i + 1]) else { return nil }
        return n
    }

    @Published var statementRequested: String?
    /// Proposal 5's first mechanism: several statements, submitted in
    /// order, each one still going through `submit` and still landing in
    /// the margin. A recipe is a macro only in the sense that someone
    /// typing quickly is.
    @Published var recipeRequested: [String]?
    /// Proposal 5's second mechanism: a half-written line, put in the
    /// command bar with the cursor where the user's own word goes. Not
    /// submitted — the whole point is that it is incomplete.
    @Published var draftRequested: String?

    /// **ARM A TOOL, THROUGH THE RAIL'S OWN FUNNEL.**
    ///
    /// The lasso and the measure tool are MODES: they change what a drag
    /// does rather than what the figure is, so nothing they do appears in
    /// the script and no instrument could reach them. `--interactiontest`
    /// could post a loop at the viewport all day and get an orbit, because
    /// the select tool is the one in force at launch.
    ///
    /// Set this and `useTool` runs, which is the same function the rail
    /// button calls. Not a second route into the mode: the only route,
    /// asked for from somewhere else.
    @Published var toolRequested: Shell.Tool?

    /// Which workspace to show, asked for from the menu bar now that the
    /// tabs are gone. Chrome: it changes what is on screen and not what the
    /// figure is, so it writes no script line.
    @Published var workspaceRequested: Workspace?

    /// **CHROME.** Which question the sequence row answers. No sentence:
    /// the figure is identical either way.
    ///
    /// **CHEMISTRY BY DEFAULT — REVERSED BY MARC ON 2026-11-25.** It was
    /// `.figure` for a day, on Fable's design and Marc's ruling of the 24th:
    /// the row doubles as a legend for the picture above it, so the panel
    /// and the figure always agree.
    ///
    /// What the day showed is that it agrees by saying nothing. A freshly
    /// loaded structure is one colour, so a figure-coloured row is one
    /// colour too, and the first thing the panel does is tell the reader
    /// something they can already see. Chemistry is information the picture
    /// does NOT carry — which residues are charged, which are aromatic —
    /// and it is there before any sentence has been written. The legend
    /// reading is still right once a figure has colours in it, and it stays
    /// one menu item away.
    ///
    /// Reversed cheaply because build 32 is the first on TestFlight and no
    /// tester has formed a habit around either answer.
    @Published var sequenceColouring: SequenceColouring = .chemistry
    /// **WHETHER A PERSON PICKED IT, as opposed to it never having been
    /// touched.**
    ///
    /// A kinase loads, KLIFS answers, the figure goes into motif colours
    /// and the legend says so — and the row above the ruler went on
    /// showing `Chemistry` selected, because `.chemistry` is the initial
    /// value and nothing told it otherwise. Two parts of one window
    /// disagreeing about what colouring is in force, which is the kind of
    /// thing a reader resolves by trusting the wrong one.
    ///
    /// `adoptMotifs` may move the row to `motif`, but only while this is
    /// false: overwriting a choice somebody made in the second before the
    /// lookup returned would be worse than the disagreement.
    @Published var sequenceColouringChosen: Bool = false
    /// Bumped when the chrome's measured insets change, so the shell can
    /// re-apply the script's camera against the visible box it now has.
    /// See `ChromeInsets.apply(to:)`.
    @Published var chromeInsetsChanged: Int = 0
    /// Which dichromacy the viewport simulates, if any. Lives here with the
    /// other menu-driven state; it is a lens, not part of the figure.
    /// **CHROME. Whether the figure carries its own site markers.**
    ///
    /// `ANNOTATION.md` §9 opens by warning that "annotation turns a
    /// structure into a Christmas tree unless its primary surface is 2D",
    /// which is why the sites live in a ribbon row. Marc asked for them on
    /// the molecule as well, and both are right: a marker is wanted when
    /// you are looking for the site and in the way when you are composing
    /// the figure around it.
    ///
    /// So it is a toggle, default ON, and it writes NO SENTENCE — the
    /// exported figure and the reloaded session are identical either way,
    /// which is the scene-versus-chrome test. An exported figure never
    /// carries them: the exporter draws the scene, and these are drawn by
    /// SwiftUI over it.
    @Published var siteMarkersVisible = true
    @Published var colourVision: ColourVision?
    /// **Which palette to draw the chrome in, or `nil` to follow macOS.**
    ///
    /// §7.2 builds two palettes independently and selects between them,
    /// which was implemented — against `@Environment(\.colorScheme)` alone.
    /// Both palettes were therefore complete and only one of them was
    /// reachable, by changing the appearance of the user's whole Mac. A
    /// preference that exists in the model and has no control is the same
    /// not-wired defect as the rest of v1.2, wearing a smaller hat.
    ///
    /// **DARK BY DEFAULT**, Marc 2026-11-27: *"make dark the default"*. Not
    /// `nil`/follow-macOS, which is what it was: a structure viewer is looked
    /// at for hours and the figure is the only bright thing on the screen
    /// that should be.
    ///
    /// NOT PERSISTED, and deliberately. Nothing else in GAWP is — no window
    /// state, no preferences file — and a stored appearance would put machine
    /// state inside every `--storeshot` render and every interaction check,
    /// so a screenshot would depend on what the last person clicked. Every
    /// launch starts dark; the switch lasts the session.
    @Published var appearance: Theme.Appearance? = .dark
    /// **Nothing leaves this Mac while this is on.**
    ///
    /// `DATASOURCES.md` §1.2. Off by default, because the app now fetches
    /// what it does not have and a user who types an accession has asked for
    /// it. On, every connector refuses and says so in the ledger — a blocked
    /// request is as interesting to an auditor as one that was made.
    @Published var airGapped = false
    /// **HOW WIDE THE SCRIPT MARGIN IS, PUBLISHED SO A VIEW CAN SEE IT.**
    ///
    /// `ChromeInsets.trailing` already holds this and the camera reads it,
    /// but it is a plain static: SwiftUI does not observe one, so a view
    /// that read it would lay itself out once against whatever value
    /// happened to be there. That is the exact defect this session already
    /// fixed twice — the sequence row reading `Engine.current`, and two
    /// stale captures in the interaction harness.
    ///
    /// The splash needs it because the canvas spans the whole window: the
    /// margin is a `safeAreaInset` on the shell, and the Metal view under it
    /// ignores the safe area, so an overlay on the canvas is laid out across
    /// the full width and the margin then covers its right third. The three
    /// doors were equal thirds of the WINDOW, and the third one was behind
    /// the script.
    @Published var marginWidth: CGFloat = 0
    /// The floating strip along the bottom — sequence, readout, command bar
    /// — published for the same reason as `marginWidth`. The splash's links
    /// row was drawn underneath it: "Marc C. Deller, D.Phil." reduced to a
    /// "c C." visible past the command bar's right edge.
    @Published var bottomStripHeight: CGFloat = 0
}

/// Receives files opened from the Finder, the Dock and `open(1)`.
///
/// SwiftUI's `onOpenURL` does not fire for a document opened this way outside
/// a `DocumentGroup`, so the app delegate is the hook that actually works.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ app: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        Task { @MainActor in FileRequests.shared.toOpen = url }
    }

    /// `--window WxH` sets the window to an exact size, in points.
    ///
    /// THE APP STORE TAKES FOUR SIZES AND NOTHING ELSE, in pixels: 1280x800,
    /// 1440x900, 2560x1600, 2880x1800. A Retina display is two pixels to the
    /// point, so a 1440x900 window captured with `screencapture -o -l <id>`
    /// is 2880x1800 exactly, and the screenshot is a crop of the real
    /// application rather than a resample of some other shape.
    ///
    /// `.defaultSize(width:height:)` WAS TRIED FIRST AND IS NOT ENOUGH: the
    /// window came up at 960x668, its declared minimum, so the hint lost to
    /// the content's own sizing. A flag that sets the frame cannot be
    /// declined, and it can be checked afterwards by reading the frame back,
    /// which is what `scripts/shots.sh` does.
    func applicationDidFinishLaunching(_ note: Notification) {
        let args = CommandLine.arguments
        // **`--dumpmenus` PRINTS THE MENU BAR AppKit ACTUALLY BUILT.**
        //
        // The menu bar is the one surface of this app a screenshot
        // cannot reach: it is not in the window, so `screencapture
        // -l<window>` never sees it, and opening a submenu needs a
        // click. Every chrome defect found so far was found by looking,
        // and the menus were the part nobody could look at — which is
        // how ⌘0 came to be bound twice and a ramp list came to exist
        // in two orders.
        //
        // This walks `NSApp.mainMenu`, not the catalogue, so it reports
        // what macOS made of the `Commands` rather than what the data
        // says it should have. Those are different claims, and only the
        // first one is what a user clicks.
        if args.contains("--dumpmenus") {
            func walk(_ menu: NSMenu, _ depth: Int) {
                for item in menu.items {
                    if item.isSeparatorItem { continue }
                    let pad = String(repeating: "  ", count: depth)
                    var line = pad + item.title
                    if !item.keyEquivalent.isEmpty {
                        line += "  [\(item.keyEquivalentModifierMask.rawValue)"
                             + ":\(item.keyEquivalent)]"
                    }
                    print(line)
                    if let sub = item.submenu { walk(sub, depth + 1) }
                }
            }
            if let main = NSApp.mainMenu { walk(main, 0) }
            exit(0)
        }
        guard let i = args.firstIndex(of: "--window"), i + 1 < args.count
        else { return }
        guard let size = GAWPApp.parseSize(args[i + 1]) else {
            FileHandle.standardError.write(Data((
                "not a size: '\(args[i + 1])'. Give it as WxH in points, "
                + "e.g. 1440x900.\n").utf8))
            exit(1)
        }
        // **IT WAITS FOR THE WINDOW, AND FAILS LOUDLY IF IT NEVER COMES.**
        //
        // This was a single `DispatchQueue.main.async`, on the reasoning
        // that SwiftUI would have made the window by the next turn of the
        // run loop. When it had not — on a launch that restores saved
        // state, or a slow first Metal device — the flag printed one line
        // to stderr and RETURNED, leaving the window at whatever size it
        // came up as. A caller that then captured it got an image of the
        // wrong shape, which is the silent wrong answer R2 forbids, and a
        // caller that checked the frame first got "no GAWP window at
        // 1440x900" with no hint that the flag had already given up.
        //
        // Ten seconds of polling, then `exit(1)`: a screenshot of the
        // wrong size is worse than no screenshot, and the exit code is
        // what a script can see.
        Self.resize(to: size, attemptsLeft: 100)
    }

    /// `static`, so the retry closure carries nothing but the size: an
    /// `AppDelegate` is not `Sendable` and sending one into
    /// `asyncAfter` does not compile. Everything this needs is on
    /// `NSApplication.shared`.
    private static func resize(to size: CGSize, attemptsLeft: Int) {
        if let window = NSApplication.shared.windows.first(where: {
            $0.isVisible && $0.contentView != nil
        }) {
            var frame = window.frame
            frame.size = size
            window.setFrame(frame, display: true)
            print("window    \(Int(size.width))x\(Int(size.height)) points")
            return
        }
        guard attemptsLeft > 0 else {
            FileHandle.standardError.write(Data((
                "--window: no window appeared in 10 s, so "
                + "\(Int(size.width))x\(Int(size.height)) was never set. "
                + "A launch that restores saved state shows no window at "
                + "all: pass -ApplePersistenceIgnoreState YES.\n").utf8))
            exit(1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            Self.resize(to: size, attemptsLeft: attemptsLeft - 1)
        }
    }
}


/// Re-applies an author's statement with a decoration the opening default
/// was carrying when that statement replaced it.
///
/// Suppression is by verb and object, so `show the protein as surface`
/// replaces `show the protein as cartoon with shadows` whole and takes the
/// tracing with it — against Marc's *"all structures should be raytraced as
/// default on load"*, and the reason a surface came out flat. The author's
/// style is theirs; a decoration they never mentioned is still the
/// default's to give, and `without shadows` takes it back.
@MainActor
func applyGrafts(_ graft: [String: [String]],
                 to statements: [Statement],
                 in scene: inout JournalledScene) {
    for st in statements {
        guard let object = st.object?.text else { continue }
        let key = "\(st.verb.rawValue) \(object.lowercased())"
        guard let add = graft[key] else { continue }
        var line = st.render()
        for name in add { line += " \(name)" }
        if let parsed = try? Canon.parse(line) { scene.apply(parsed) }
    }
}

@main
struct GAWPApp: App {

    /// **THE MENUS READ THIS, SO THE APP HAS TO OBSERVE IT.**
    ///
    /// Two menu titles are computed from `FileRequests.shared` — the
    /// air-gap item and the site-markers item — and this type held no
    /// observed object at all, only the delegate adaptor. So the menu
    /// always read "Air-Gap Mode: Off" and "Hide Site Markers" whatever
    /// the state was, and air-gap mode is shown nowhere else in the
    /// interface: a user could not tell whether the one setting that stops
    /// the app touching the network was on. Found in fable's end-to-end
    /// review, 2026-11-29.
    @ObservedObject private var requests = FileRequests.shared

    /// One menu item per catalogue entry, shortcut and all.
    ///
    /// `@ViewBuilder` over the array rather than a `ForEach`, because a
    /// `CommandMenu` wants static content and a `ForEach` inside one does
    /// not pick up `keyboardShortcut`.
    /// Computed OUTSIDE the builder: a `@ViewBuilder` closure takes views,
    /// not statements, and `mods.insert(…)` returns a tuple it then tried to
    /// render.
    static func modifiers(_ c: MenuCommand) -> EventModifiers {
        var m: EventModifiers = [.command]
        if c.shift { m.insert(.shift) }
        if c.option { m.insert(.option) }
        return m
    }

    /// **PROPOSAL 1'S TREE, DRAWN.**
    ///
    /// `@ViewBuilder` and recursive, because the tree nests: Show ▸
    /// Protein as ▸ Cartoon is three levels and the renderer should not
    /// care how deep it goes.
    @ViewBuilder
    static func entries(_ tree: [MenuEntry]) -> some View {
        ForEach(Array(tree.enumerated()), id: \.offset) { _, e in
            switch e {
            case let .command(c):
                menuButton(c)
            case let .submenu(title, kids):
                Menu(title) { nested(kids) }
            case let .recipe(title, lines):
                Button(title) {
                    FileRequests.shared.recipeRequested = lines
                }
            case let .fillIn(title, template):
                Button(title) {
                    FileRequests.shared.draftRequested = template
                }
            }
        }
    }

    /// **THE RECURSION GOES THROUGH A CONCRETE TYPE.**
    ///
    /// `entries` calling itself makes its `some View` depend on itself,
    /// which the compiler rejects — "defines the opaque type in terms of
    /// itself". `AnyView` is a type the cycle can be cut with: one box
    /// per submenu, built once when the menu bar is assembled, not per
    /// frame.
    static func nested(_ tree: [MenuEntry]) -> AnyView {
        AnyView(entries(tree))
    }

    @ViewBuilder
    static func menuButton(_ c: MenuCommand) -> some View {
        if let k = c.key {
            Button(c.title) {
                FileRequests.shared.statementRequested = c.sentence
            }
            .keyboardShortcut(KeyEquivalent(k), modifiers: modifiers(c))
        } else {
            Button(c.title) {
                FileRequests.shared.statementRequested = c.sentence
            }
        }
    }

    static func items(_ commands: [MenuCommand]) -> some View {
        ForEach(commands, id: \.title) { c in
            if let k = c.key {
                Button(c.title) {
                    FileRequests.shared.statementRequested = c.sentence
                }
                .keyboardShortcut(KeyEquivalent(k), modifiers: modifiers(c))
            } else {
                Button(c.title) {
                    FileRequests.shared.statementRequested = c.sentence
                }
            }
        }
    }

    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    /// Diagnostic only, behind an environment variable: prints argv exactly
    /// as the process received it. Added while tracing a macOS 26 launch
    /// stall, and kept because a flag the app cannot see is indistinguishable
    /// from a flag it ignores.
    static let argvEcho: Void = {
        if ProcessInfo.processInfo.environment["GAWP_ARGV_DEBUG"] != nil {
            FileHandle.standardError.write(
                Data("argv \(CommandLine.arguments)\n".utf8))
        }
    }()

    /// A figure rendered offscreen, shown in place of the Metal canvas while
    /// a `--storeshot` snapshot is taken. Nil in every normal run.
    ///
    /// Static because `ImageRenderer` builds a fresh `ShellView()` with no
    /// way to pass state in, and the alternative -- threading an optional
    /// through every view between here and the canvas -- would put snapshot
    /// plumbing in the signature of code that has nothing to do with it.
    /// **THE CAMERA THE SNAPSHOT'S FIGURE WAS RENDERED WITH.**
    ///
    /// `storeFigure` frames a camera of its own and renders the molecule
    /// offscreen with it; the chrome is then drawn by `ImageRenderer` over
    /// the top, and its scale bar read `engine.camera` — which in a
    /// snapshot run was a default `Camera()` that had never been framed to
    /// anything. So every App Store screenshot carried a bar describing a
    /// camera with no relation to the picture beside it.
    ///
    /// Measured on 2026-11-27 from `--storeshot ... 1440x900`: the bar was
    /// 76.5 pt long and labelled **2 Å**, which is 38.25 pt/Å, while 1UBQ
    /// — 30.9 × 33.8 × 38.0 Å, computed from the fixture — was drawn 430 pt
    /// across, which is about 12 pt/Å. The bar was three times too long,
    /// and §2 is explicit that a wrong scale is worse than none.
    ///
    /// Two sources for one fact, which is the shape of most of what this
    /// project has had to fix.
    /// What the snapshot's scale bar ended up claiming, so the run can
    /// print it and `ci.sh` can judge it against the molecule that was
    /// drawn. See `--storeshot`'s `scale` line.
    @MainActor static var snapshotPointsPerAngstrom: Double = 0
    /// The radius the snapshot's scene was framed to, in ångströms.
    @MainActor static var snapshotRadius: Double = 0
    @MainActor static var snapshotCamera: Camera?
    @MainActor static var snapshotFigure: CGImage?

    /// The script the MARGIN shows while a snapshot is taken.
    ///
    /// Same reason as `snapshotFigure`, and the same shape: `ImageRenderer`
    /// builds a fresh `ShellView()`, so the live `scene.script` is empty and
    /// the margin renders as an empty column. That is not a defect in the
    /// margin -- the Metal canvas is blank in these renders for the same
    /// reason -- but a store screenshot that shows GAWP's headline surface
    /// EMPTY would be advertising the wrong thing. Nil in every normal run,
    /// and read only where the live script would otherwise be.
    @MainActor static var snapshotScript: [String]?
    /// **THE STRUCTURE AND SCENE A SNAPSHOT SHOULD SHOW.**
    ///
    /// Without these a screenshot is a shell with no structure: no sequence
    /// panel, no state header, no sites row — and those are exactly the
    /// surfaces Marc reviews from screenshots. Every chrome shot taken
    /// during this project has shown the figure and the margin and nothing
    /// else, so the panel under the figure has never once been looked at in
    /// an image, which is how a ruler that selected the wrong residue
    /// survived.
    ///
    /// The shell's `@State` properties take their INITIAL values from
    /// these, because a snapshot runs through `ImageRenderer` and
    /// `onAppear` never fires — so there is no load path to set them later.
    @MainActor static var snapshotStructure: Structure?
    @MainActor static var snapshotScene: JournalledScene?

    /// True while `ImageRenderer` is rasterising the shell.
    ///
    /// Read by `glassSurface` and by the margin, both of which must stand
    /// down to something the rasteriser can draw. Set from the
    /// `--screenshot` and `--storeshot` paths, and false in every normal
    /// run, so what a user sees is always the real material.
    nonisolated(unsafe) static var isRenderingSnapshot = false

    /// The command line to draw as TEXT during a snapshot, since a
    /// `TextField` is a representable `ImageRenderer` cannot draw either.
    /// Nil in every normal run; empty string means "show the placeholder".
    @MainActor static var snapshotUtterance: String?

    init() {
        // `--screenshot <path> [light|dark] [WxH]` renders the chrome to a
        // PNG and exits, with NO WINDOW SERVER INVOLVED.
        //
        // THE CANVAS IS NOT IN IT. `ImageRenderer` rasterises SwiftUI and
        // cannot draw an `NSViewRepresentable` over a Metal layer, so where
        // the structure should be it paints a yellow field with a red
        // prohibition sign, and does the same to the bottom bar. That is the
        // honest failure and it is why these images CANNOT BE USED AS APP
        // STORE SCREENSHOTS, which need `screencapture` and the Screen
        // Recording permission. What this flag is for is the chrome.
        //
        // `INTERFACE.md` §7.3 asks for the Python tells to be re-run "against
        // the real app", and `screencapture` cannot produce an image in a
        // headless session. `ImageRenderer` draws a SwiftUI view straight to a
        // bitmap, so the chrome can be LOOKED AT — which is what tells 2
        // (gradients and bevels) and 4 (modal dialogs) actually ask for, and
        // what a source-level assertion can only approximate.
        let args = CommandLine.arguments
        // `--storeshot` IS `--screenshot` WITH A FIGURE IN IT.
        //
        // Same renderer, same chrome, same sizes. The difference is that a
        // real figure is rendered offscreen first and shown where the Metal
        // canvas would be, and the command line is drawn as text -- the two
        // places `ImageRenderer` paints a placeholder. See `storeFigure`.
        let wantsStore = args.contains("--storeshot")
        guard let i = args.firstIndex(of: wantsStore ? "--storeshot"
                                                     : "--screenshot"),
              i + 1 < args.count else { return }
        let path = args[i + 1]
        GAWPApp.isRenderingSnapshot = true
        // **THE MARGIN GETS THE SCRIPT A SNAPSHOT WAS GIVEN.** `--script` is
        // handled by the live app in `onAppear`, which never runs for an
        // `ImageRenderer` pass, so without this the column is empty in every
        // chrome and store render. Read straight from the file rather than
        // from the scene, because there is no scene yet.
        if let j = args.firstIndex(of: "--script"), j + 1 < args.count,
           let text = try? String(contentsOfFile: args[j + 1],
                                  encoding: .utf8) {
            GAWPApp.snapshotScript = text
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map(String.init)
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            if ProcessInfo.processInfo.environment["GAWP_ARGV_DEBUG"] != nil {
                FileHandle.standardError.write(Data(
                    "margin \(GAWPApp.snapshotScript?.count ?? -1) line(s)\n"
                        .utf8))
            }
        }
        // **AND THE STRUCTURE THE SCRIPT LOADS**, so a screenshot shows
        // the sequence panel, the state header and the sites row rather
        // than a shell with a picture in it. See `snapshotStructure`.
        //
        // The scene is built by APPLYING the script through the real
        // `SceneState`, not by setting state by hand: a screenshot of a
        // hand-set state is a screenshot of something the app cannot
        // produce, which is worse than no screenshot.
        if let lines = GAWPApp.snapshotScript {
            var built = JournalledScene()
            for line in lines {
                guard let st = try? Canon.parse(line) else { continue }
                if st.verb == .load, let object = st.object,
                   GAWPApp.snapshotStructure == nil {
                    let path = object.text
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                    GAWPApp.snapshotStructure =
                        try? StructureFile.read(
                            contentsOf: URL(fileURLWithPath: path))
                }
                built.apply(st)
            }
            // The load defaults too, or the panel shows a structure with no
            // style on it — which is not what opening a file looks like.
            //
            // **MINUS WHAT THE SCRIPT ALREADY SAID.** These were applied ON
            // TOP of the statements just replayed above, so the panel showed
            // the defaults over the author's own script — the same defect as
            // the load path, one of four callers found by grepping for them
            // rather than assuming there was one.
            if let st = GAWPApp.snapshotStructure {
                let replayed = built.scene.script.compactMap {
                    try? Canon.parse($0)
                }
                let look = Defaults.scriptLines(
                    chainCount: LoadDefaults.polymerChainCount(st),
                    isPredicted: LoadDefaults.looksPredicted(st),
                    subject: LoadDefaults.polymerSubject(st),
                    hasSmallMolecules: LoadDefaults.hasSmallMolecules(st),
                    hasMetals: LoadDefaults.hasMetals(st),
                    notOverwriting: replayed)
                for line in look.emit {
                    if let parsed = try? Canon.parse(line) { built.apply(parsed) }
                }
                applyGrafts(look.graft, to: replayed, in: &built)
            }
            GAWPApp.snapshotScene = built
        }
        let scheme: ColorScheme =
            args.count > i + 2 && args[i + 2] == "light" ? .light : .dark
        // **AND THE PREFERENCE, NOT ONLY THE ENVIRONMENT.**
        //
        // `scheme` is the SwiftUI `\.colorScheme` the snapshot renders
        // under, and the chrome's palette is `Theme.of(preference:system:)`
        // — so the moment the appearance preference stopped being `nil`
        // (dark became the default on 2026-11-27) the preference overrode
        // this and `--screenshot <path> light` rendered DARK. The flag did
        // not fail or warn; it silently did nothing, which is the same
        // defect as a guard that cannot fail with the sign reversed.
        //
        // Caught by passing `light` and looking at the image, which was
        // identical to the dark one pixel for pixel.
        FileRequests.shared.appearance = scheme == .light ? .light : .dark
        // AN OPTIONAL `WxH`, IN POINTS, because the store will not take the
        // default. macOS accepts exactly 1280x800, 1440x900, 2560x1600 or
        // 2880x1800 PIXELS, and the renderer draws at scale 2, so the store
        // shot is `--screenshot <path> dark 1440x900`. The default stays
        // 1100x720 so that `INTERFACE.md` §7.3's existing use is unchanged:
        // those images are read by a person looking at the chrome, not
        // uploaded anywhere.
        var size = CGSize(width: 1100, height: 720)
        if args.count > i + 3 {
            guard let parsed = GAWPApp.parseSize(args[i + 3]) else {
                FileHandle.standardError.write(Data((
                    "not a size: '\(args[i + 3])'. Give it as WxH in points, "
                    + "e.g. 1440x900, which at scale 2 is the 2880x1800 the "
                    + "App Store asks for.\n").utf8))
                exit(1)
            }
            size = parsed
        }
        if wantsStore {
            // **THE MARGIN SHOWS THE SCRIPT THAT MADE THE FIGURE.**
            //
            // `storeFigure` renders from `storeShotScript`, so feeding the
            // margin the user's `--script` put two different scripts in one
            // image: the column read "show the protein as cartoon in light
            // grey" beside a figure coloured by rainbow. A screenshot whose
            // words contradict its picture is worse than one with no words.
            GAWPApp.snapshotScript = Self.storeShotScript
            // The PANEL's structure must be the one the FIGURE was rendered
            // from, or the image puts one chain's sequence under another's
            // picture.
            GAWPApp.snapshotStructure = try? StructureFile.read(
                contentsOf: URL(fileURLWithPath: "fixtures/cif/1ubq.cif"))
            if let st = GAWPApp.snapshotStructure {
                var built = JournalledScene()
                let shot = Self.storeShotScript.compactMap {
                    try? Canon.parse($0)
                }
                for parsed in shot { built.apply(parsed) }
                // The store shot's own script states the style and the
                // colour, so the defaults must not be laid over it: the
                // picture is supposed to be what those three lines produce.
                let look = Defaults.scriptLines(
                    chainCount: LoadDefaults.polymerChainCount(st),
                    isPredicted: LoadDefaults.looksPredicted(st),
                    subject: LoadDefaults.polymerSubject(st),
                    hasSmallMolecules: LoadDefaults.hasSmallMolecules(st),
                    hasMetals: LoadDefaults.hasMetals(st),
                    notOverwriting: shot)
                for line in look.emit {
                    if let parsed = try? Canon.parse(line) { built.apply(parsed) }
                }
                applyGrafts(look.graft, to: shot, in: &built)
                GAWPApp.snapshotScene = built
            }
            // THE FIGURE FIRST, because the chrome render reads the static.
            // A failure here is reported and NOT papered over: a store
            // screenshot with a placeholder in it is exactly what this flag
            // exists to stop, so it must not be written at all.
            do {
                GAWPApp.snapshotFigure = try GAWPApp.storeFigure(
                    size: size, scheme: scheme)
                GAWPApp.snapshotUtterance = GAWPApp.storeShotScript.last ?? ""
            } catch {
                FileHandle.standardError.write(Data((
                    "could not render the figure for the store shot: "
                    + "\(error)\n").utf8))
                exit(1)
            }
        }
        let wrote = GAWPApp.renderChrome(to: path, scheme: scheme,
                                         size: size)
        exit(wrote ? 0 : 1)
    }

    /// `WxH` in points, or nil. Rejects zero and negative dimensions, since a
    /// renderer handed those returns an image rather than an error and the
    /// result is a file that looks like a screenshot and is not one.
    static func parseSize(_ text: String) -> CGSize? {
        let parts = text.lowercased().split(separator: "x")
        guard parts.count == 2,
              let w = Int(parts[0]), let h = Int(parts[1]),
              w > 0, h > 0 else { return nil }
        return CGSize(width: w, height: h)
    }

    @MainActor
    /// Renders a real figure offscreen, for `--storeshot` to show where the
    /// Metal canvas would be.
    ///
    /// **THIS IS THE APP'S OWN RENDERER, not a stand-in.** It loads a
    /// bundled structure, applies the same load defaults the app applies,
    /// builds the scene through `SceneRenderer` and draws it with
    /// `ImpostorRenderer` at the export sampling. The result is the figure
    /// the app would show, which is what makes compositing it into the
    /// chrome an accurate picture rather than a mock-up.
    static func storeFigure(size: CGSize, scheme: ColorScheme) throws -> CGImage {
        let fixtures = Bundle.main.resourceURL?
            .appendingPathComponent("fixtures/cif") 
        let candidates = [
            fixtures?.appendingPathComponent("1ubq.cif"),
            URL(fileURLWithPath: "fixtures/cif/1ubq.cif"),
        ].compactMap { $0 }
        guard let url = candidates.first(where: {
            FileManager.default.fileExists(atPath: $0.path) }) else {
            throw StoreShotFailure.noStructure
        }
        let structure = try StructureFile.read(contentsOf: url)
        // THE SAME DEFAULTS THE APP APPLIES ON LOAD, so the screenshot shows
        // what someone actually sees on opening this file.
        var scene = SceneState()
        // **A SCRIPT SOMEONE WOULD ACTUALLY TYPE**, run through the real
        // parser and the real scene, not a hand-set state.
        //
        // The load defaults alone leave the ordered waters on, as spheres at
        // full van der Waals radius, and that IS the app's honest default:
        // `GRAMMAR.md` §11's decision log says "a house style cannot quietly
        // hide waters in every figure of a paper", and Marc's own correction
        // in `ANNOTATION.md` is that waters "are structural". Hiding them by
        // default would be the silent substitution this project forbids.
        //
        // So the screenshot shows a user HIDING THEM BY TYPING, which is
        // what a structural biologist does, and the command bar below shows
        // the line that did it. Every statement here parses; if one stopped
        // parsing the figure would change and this would need updating,
        // which `StoreShotTests` asserts rather than leaving to chance.
        for line in Self.storeShotScript {
            guard let parsed = try? Canon.parse(line) else {
                throw StoreShotFailure.scriptNoLongerParses(line)
            }
            _ = scene.apply(parsed)
        }
        let renderer = try ImpostorRenderer()
        let built = try SceneRenderer.build(
            scene: scene, structure: structure, device: renderer.device,
            surfaces: .mesh, notify: { _ in })
        var camera = Camera()
        camera.frame(points: built.framingPoints, aspect: Float(size.width / size.height))
        // **AND THE CHROME IS TOLD WHICH CAMERA THIS IS.** See
        // `snapshotCamera`: the scale bar is drawn by a different pass and
        // used to describe a camera that had never seen this structure.
        GAWPApp.snapshotCamera = camera
        GAWPApp.snapshotRadius = Double(built.radius)
        // Scale 2, matching `renderChrome`, so the figure is not soft beside
        // chrome drawn at twice the point size.
        let w = Int(size.width) * 2, h = Int(size.height) * 2
        // The same band the viewport and the CLI use, on the same
        // condition: the surface alone in the ribbon buffer.
        renderer.seamBand = built.surfaceInRibbon
            ? InterleavedMesh.seamBand : 0
        defer { renderer.seamBand = 0 }
        let frame = try renderer.render(
            geometry: built.geometry, bonds: built.bonds,
            ribbon: built.ribbon, instances: built.instances,
            camera: camera, width: w, height: h,
            clear: MTLClearColor(red: 0.04, green: 0.04, blue: 0.045, alpha: 1),
            samples: ExportSampling.settle,
            // The same accumulation pass the CLI uses. A surface asked for
            // at 50% is not in `ribbon` — that mesh is the opaque pass —
            // so an export that leaves this out draws no surface at all.
            transparent: built.transparentSurface.map {
                ($0, built.surfaceAlpha)
            })
        return try FigureImage.make(rgba: frame.colour, width: w, height: h)
    }

    /// The script the store screenshot depicts, in the order a person types
    /// it. Public so a test can run every line through the parser.
    static let storeShotScript = [
        "show the protein as cartoon",
        "colour the protein by rainbow",
        "hide water",
    ]

    enum StoreShotFailure: Error, CustomStringConvertible {
        case noStructure
        case scriptNoLongerParses(String)
        var description: String {
            switch self {
            case .noStructure:
                "no bundled structure to draw: looked for fixtures/cif/"
                + "1ubq.cif in the bundle and beside the working directory"
            case .scriptNoLongerParses(let line):
                "the store screenshot's own script no longer parses: "
                + "\(line). The picture would silently change, so it is "
                + "refused rather than written."
            }
        }
    }

    /// **RETURNS WHETHER IT WROTE THE FILE**, 2026-11-27.
    ///
    /// Every failure path here printed a diagnosis to stderr and `return`ed,
    /// and the one caller then ran `exit(0)` — so `--screenshot` told the
    /// reader it had failed and told the SHELL it had succeeded. `ci.sh`
    /// rendered to `/tmp`, which a sandboxed app may not write, and the
    /// `if !` guarding that call never fired: the stage went on to report
    /// "no file at /tmp/…", which is the right message about the wrong
    /// thing, three steps from the cause.
    ///
    /// A command that cannot do its job must say so in the one place a
    /// script reads.
    @discardableResult
    static func renderChrome(
        to path: String, scheme: ColorScheme,
        size: CGSize = CGSize(width: 1100, height: 720)) -> Bool {
        let renderer = ImageRenderer(content:
            ShellView()
                .frame(width: size.width, height: size.height)
                .environment(\.colorScheme, scheme))
        renderer.scale = 2
        // **TWO PASSES, because one shows the app before its own script.**
        //
        // `ImageRenderer` takes a synchronous snapshot. The launch script
        // runs from `onAppear`, so the first image is the view as it was
        // BEFORE the script's state reached it: the annotation overlay drew
        // nothing while the sequence ribbon's asserted lane showed both
        // annotations, because the lane's data had been baked into state
        // and the overlay's had not yet been handed down.
        //
        // A screenshot that shows a stale frame is worse than no screenshot,
        // because it is read as evidence. Spinning the run loop between the
        // two passes lets the state settle and makes the second image what
        // the app actually looks like.
        _ = renderer.cgImage
        RunLoop.current.run(until: Date().addingTimeInterval(0.75))
        guard let image = renderer.cgImage else {
            FileHandle.standardError.write(Data("render failed\n".utf8))
            return false
        }
        // "CANNOT WRITE" WAS THE WRONG DIAGNOSIS.
        //
        // Once the App Store sandbox went on, this stopped working: a
        // sandboxed app may write only to its container and to files the user
        // picked in a panel, and `--screenshot` is a developer flag with
        // neither. The message blamed the path, which sent me looking at
        // permissions on a directory that was perfectly fine.
        //
        // So it says which of the two it is, and names the container — the
        // one place that always works — rather than leaving the reader to
        // discover the sandbox for themselves.
        guard let dest = CGImageDestinationCreateWithURL(
            URL(fileURLWithPath: path) as CFURL,
            UTType.png.identifier as CFString, 1, nil) else {
            let home = NSHomeDirectory()
            let sandboxed = home.contains("/Containers/")
            let why = sandboxed
                ? "cannot write \(path): the app is sandboxed and may write "
                    + "only inside its container.\nTry: --screenshot "
                    + "\(home)/shot.png"
                : "cannot write \(path)"
            FileHandle.standardError.write(Data((why + "\n").utf8))
            return false
        }
        CGImageDestinationAddImage(dest, image, nil)
        // **AND FINALIZE CAN FAIL TOO.** It was discarded with `_ =`, so a
        // destination that opened and would not close reported success
        // exactly like one that worked.
        guard CGImageDestinationFinalize(dest) else {
            FileHandle.standardError.write(Data(
                "cannot write \(path): the image would not encode\n".utf8))
            return false
        }
        print("wrote \(path)  \(image.width)×\(image.height)  \(scheme)")
        // **WHAT THE SCALE BAR CLAIMED, FOR A CHECK OUTSIDE THE APP.**
        //
        // The bar is computed in a view, from the camera, the canvas and
        // the snapshot's fit — so nothing else knows it, a view cannot
        // fail a build, and the only honest judge of it is arithmetic
        // against the molecule that was drawn. See `scale-check.sh`.
        let ppa = GAWPApp.snapshotPointsPerAngstrom
        let r = GAWPApp.snapshotRadius
        if ppa > 0, r > 0 {
            print(String(format: "scale     %.2f pt/Å · the figure is "
                         + "%.0f pt across · radius %.1f Å", ppa, 2 * r * ppa, r))
        }
        return true
    }

    var body: some SwiftUI.Scene {
        WindowGroup("GAWP") {
            ShellView()
                // §7.1: 120 Hz interaction, nothing ever shows a spinner.
                .frame(minWidth: 960, minHeight: 640)
        }
        // 1440x900 POINTS, which is 2880x1800 pixels on a Retina display and
        // one of exactly four sizes the App Store accepts. A first window
        // that is already the right shape means a store screenshot is a crop
        // of the real application rather than a resampled approximation of
        // it, and a new user gets a window with room for the rail, the canvas
        // and the script side by side. `defaultSize` applies to a window with
        // no saved state, so it sets the first run and never fights a window
        // the user has since moved or resized.
        .defaultSize(width: 1440, height: 900)
        .windowStyle(.hiddenTitleBar)
        .commands {
            // ⌘O, where every Mac user's hand already goes. Replacing
            // `.newItem` rather than adding a group, because GAWP has no
            // concept of a new empty document and leaving "New" in a menu
            // that cannot do it is its own small lie.
            // **OUR OWN ABOUT BOX**, because the standard panel takes
            // extra content only as a `Credits` resource and the links
            // Marc asked for are the point of it. See `AboutCard`.
            CommandGroup(replacing: .appInfo) {
                Button("About GAWP") {
                    FileRequests.shared.showingAbout = true
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("Open Structure…") { GAWPApp.presentOpenPanel() }
                    .keyboardShortcut("o")
            }
            // **⌘Z AND ⇧⌘Z, 2026-11-27.** Marc asked for undo having
            // declined it the day before. Through `statementRequested`'s
            // sibling counters rather than a sentence: undo is an edit to
            // the SCRIPT, and the script is the record — a line removed is
            // visible in the script itself, so there is nothing for a
            // statement to record. See `ScriptWorkspace.undoLast`.
            //
            // Replacing `.undoRedo` rather than adding a group: macOS puts
            // Undo and Redo at the top of Edit, and SwiftUI's own items are
            // wired to a document undo manager GAWP does not have — they
            // were there, greyed out, doing nothing.
            // **THE HELP MENU TYPES `help`.** macOS puts a Help menu on
            // every app and SwiftUI's default item opens a help book GAWP
            // does not ship — it was there, and it did nothing. The
            // conventional place a Mac user looks now reaches the thing a
            // GAWP user would type, which is also the only help there is.
            CommandGroup(replacing: .help) {
                Button("What You Can Say") {
                    FileRequests.shared.showingHelp = true
                }
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") { FileRequests.shared.undo += 1 }
                    .keyboardShortcut("z")
                Button("Redo") { FileRequests.shared.redo += 1 }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .saveItem) {
                // **⌘S SAVES THE SESSION, 2026-11-27.** It was bound to
                // Export Figure and nothing in the app wrote the script
                // anywhere, so closing GAWP lost the figure — Marc's own
                // words when he picked this off fable's E.7 list.
                //
                // Through `statementRequested`, like every other menu item:
                // the click is a way of TYPING `save the session`, so it
                // goes through the same `submit` the command bar uses and
                // there is no second route into the app.
                Button("Save Session…") {
                    FileRequests.shared.statementRequested = "save the session"
                }
                .keyboardShortcut("s")
                Button("Export Figure…") {
                    FileRequests.shared.exportRequested = true
                }
                .keyboardShortcut("e")
                // **AND THE SESSION NOBODY SAVED, 2026-11-28.** GAWP writes
                // the script into its container after every statement (see
                // `SessionRecovery`), so a crash or a force-quit no longer
                // loses it. This is how it comes back.
                //
                // A MENU ITEM RATHER THAN AN AUTOMATIC REPLAY. The splash
                // is deliberate — three doors, Marc's pick — and silently
                // reopening a session on launch would change what GAWP does
                // when it starts, which is a bigger decision than this one.
                // A line on the first card says the file is there; this is
                // the way back to it.
                Divider()
                Button("Recover Last Session") {
                    FileRequests.shared.recoverRequested += 1
                }
            }
            // **THE GRAMMAR, AS A MENU BAR.** Marc: "where are the menus at
            // the top?" There were four items; GAWP has twenty verbs.
            //
            // Each menu is built from `MenuCatalogue`, which is in the
            // library and whose every sentence is run through `Canon.parse`
            // by `MenuCatalogueTests` — a menu item naming a sentence the
            // grammar cannot read is a dead item, and that is the kind of
            // thing nobody finds until they click it. One such item
            // ("Vermillion") was caught that way before it shipped.
            //
            // Nothing here touches the scene. Each item puts its sentence on
            // `statementRequested` and the shell submits it through the same
            // `submit` the command bar uses, so a menu click lands in the
            // script and the margin like any other statement.
            CommandMenu("Select") { Self.entries(MenuCatalogue.selectTree) }
            CommandMenu("Show") { Self.entries(MenuCatalogue.showTree) }
            CommandMenu("Colour") { Self.entries(MenuCatalogue.colourTree) }
            CommandMenu("Measure") { Self.entries(MenuCatalogue.measureTree) }
            CommandMenu("Recipes") { Self.entries(MenuCatalogue.recipeTree) }
            // **WHAT THE ROW OF TABS AND ICONS USED TO CARRY.**
            //
            // The row came out of the window on 2026-11-26 so that GAWP is
            // driven by sentences. §2's rule survives it — "⌘K is never the
            // only route to a feature" — because these two menus are now
            // that other route.
            //
            // CHROME, SO NO SENTENCE, by Fable's rule 3: would the exported
            // figure, or the session on reload, differ? Which workspace is
            // on screen and which gesture the pointer is armed with change
            // neither, exactly as the camera and the sequence colouring do
            // not.
            CommandMenu("Workspace") {
                ForEach(Workspace.allCases, id: \.rawValue) { w in
                    Button(w.title) {
                        FileRequests.shared.workspaceRequested = w
                    }
                    .keyboardShortcut(
                        KeyEquivalent(Character("\(w.shortcutIndex)")),
                        modifiers: .command)
                }
            }
            CommandMenu("Tool") {
                // The three MODES only. The other four icons on that row —
                // cartoon, sticks, surface, map — wrote statements through
                // `Shell.Tool.statement`, and those sentences are in the
                // Show menu and can be typed, so they need no second route
                // here. A mode is the one thing the row carried that the
                // language cannot say.
                ForEach(Shell.Tool.allCases.filter { $0.group == 0 },
                        id: \.rawValue) { tool in
                    Button(tool.rawValue.capitalized) {
                        FileRequests.shared.toolRequested = tool
                    }
                }
            }
            // `STYLE.md` §9's toggle. In a VIEW menu, not a figure one,
            // because it is a lens: it changes how you are looking at the
            // figure and not what the figure is. That is also why it writes
            // no script line — the same category as orbiting the camera.
            //
            // ~8% of men have red–green CVD, and the author cannot tell by
            // looking, because the colours look fine to them.
            // APPEARANCE, IN THE VIEW MENU, where macOS users look for it.
            //
            // Both palettes were complete and only the system's choice could
            // reach them. Three states rather than two: "System" has to be
            // nameable, or a user who switches to Light can never get back to
            // following their Mac without quitting.
            // **VIEW WAS TWENTY-FIVE ITEMS OF FOUR DIFFERENT KINDS.**
            //
            // Fable's defect 8, and the one proposal 1 cannot fix by
            // itself: View is not a verb, so "the menu's name is the
            // first word of the line it writes" says nothing about it.
            // What it held was six sequence colourings, a marker toggle,
            // two camera commands, four panel toggles, three sequence
            // zooms, three appearances, an air-gap switch and four
            // colour-vision settings — in one flat list, in that order,
            // with the camera buried in the middle of it.
            //
            // Grouped by what the item acts on, which is the only thing
            // the four kinds differ by: the figure's camera, the
            // window's panels, the sequence row, and the app itself.
            //
            // **ALL OF IT IS STILL CHROME AND STILL WRITES NO
            // SENTENCE** — Fable's rule 3: would the exported figure, or
            // the session on reload, differ? It would not. The camera
            // group is the exception and always was: those two come from
            // `MenuCatalogue.view` and go through `submit` like every
            // other sentence.
            CommandGroup(after: .toolbar) {
                Divider()
                // The camera, FIRST and not buried: it is the only group
                // here that changes the figure, and ⌘0 is the shortcut a
                // PyMOL or ChimeraX user reaches for without looking.
                Self.entries(MenuCatalogue.viewTree)
                Divider()
                Menu("Panels") {
                    Button("Show or Hide Script") {
                        FileRequests.shared.toggleScript += 1
                    }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    Button("Show or Hide Sequence") {
                        FileRequests.shared.toggleSequence += 1
                    }
                    .keyboardShortcut("b", modifiers: [.command, .option])
                    Button("Focus Mode") {
                        FileRequests.shared.toggleFocus += 1
                    }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                    Button("Find Residue or Motif…") {
                        FileRequests.shared.focusSearch += 1
                    }
                    .keyboardShortcut("f", modifiers: [.command, .option])
                }
                Menu("Sequence") {
                    Button("Zoom In") {
                        FileRequests.shared.zoomIn += 1
                    }
                    .keyboardShortcut("]", modifiers: [.command])
                    Button("Zoom Out") {
                        FileRequests.shared.zoomOut += 1
                    }
                    .keyboardShortcut("[", modifiers: [.command])
                    // **⌥⌘0, BECAUSE ⌘0 IS ALREADY TAKEN.**
                    // `MenuCatalogue.viewTree` binds ⌘0 to `look at
                    // atoms` — "Look at Everything". Two menu items
                    // sharing a shortcut is not two ways to do
                    // something: AppKit fires one and the other
                    // advertises a key that does nothing, with no
                    // warning at build time and nothing on screen to
                    // say which lost. The 3D view keeps the bare ⌘0,
                    // which is what "fit everything" means in PyMOL
                    // and ChimeraX; the sequence panel's own fit takes
                    // the modifier, beside its ⌘[ and ⌘] neighbours.
                    Button("Fit Chain") {
                        FileRequests.shared.fitChain += 1
                    }
                    .keyboardShortcut("0", modifiers: [.command, .option])
                    Divider()
                    // The sequence row's colouring is a question about
                    // the row, not about the figure: it changes which
                    // question the row answers, so it belongs under the
                    // row and not beside the figure's own colourings.
                    Menu("Colour") {
                        ForEach(SequenceColouring.allCases,
                                id: \.rawValue) { c in
                            Button(c.label) {
                                FileRequests.shared.sequenceColouringChosen = true
                                FileRequests.shared.sequenceColouring = c
                            }
                        }
                    }
                }
                // The markers are drawn over the figure by SwiftUI and
                // never enter it, so an export is identical either way.
                Button(FileRequests.shared.siteMarkersVisible
                       ? "Hide Site Markers" : "Show Site Markers") {
                    FileRequests.shared.siteMarkersVisible.toggle()
                }
                Divider()
                Menu("Appearance") {
                    // Three states rather than two: "System" has to be
                    // nameable, or a user who switches to Light can
                    // never get back to following their Mac without
                    // quitting.
                    Button("System") {
                        FileRequests.shared.appearance = nil
                    }
                    ForEach(Theme.Appearance.allCases, id: \.rawValue) { a in
                        Button(a.rawValue.capitalized) {
                            FileRequests.shared.appearance = a
                        }
                    }
                }
                // **ACCESSIBILITY IS A SUBMENU, NOT A SECOND GROUP.** The
                // four colour-vision items were in their own
                // `CommandGroup(after: .toolbar)`, which is why they
                // appeared at the very bottom of View under a divider
                // with no heading — four items whose relationship to
                // each other, and to everything above them, the menu
                // never stated.
                //
                // ~8% of men have red–green CVD, and the author cannot
                // tell by looking, because the colours look fine to them.
                Menu("Colour Vision") {
                    Button("Normal") {
                        FileRequests.shared.colourVision = nil
                    }
                    ForEach(ColourVision.allCases, id: \.rawValue) { kind in
                        Button("Simulate \(kind.displayLabel)") {
                            FileRequests.shared.colourVision = kind
                        }
                    }
                }
                Divider()
                // §1.2's switch, where a user can find it rather than in
                // a preferences sheet the app is not allowed to have.
                Button(FileRequests.shared.airGapped
                       ? "Air-Gap Mode: On — nothing leaves this Mac"
                       : "Air-Gap Mode: Off") {
                    FileRequests.shared.airGapped.toggle()
                }
            }
        }
    }

    /// The open panel, which is also how a SANDBOXED app earns the right to
    /// read the file at all: the entitlement permits user-selected files, and
    /// the panel is what makes a file user-selected.
    @MainActor
    /// **THE STRUCTURES SHIPPED INSIDE THE APP, READ RATHER THAN LISTED.**
    ///
    /// A new user with no PDB file to hand is stuck on an empty canvas, so
    /// the splash offers what is already there. Read from the bundle every
    /// time: a hard-coded list of accessions is a claim about the app's own
    /// contents made in the file least likely to be updated when they
    /// change, and the chips on the splash are the copy nobody re-checks.
    ///
    /// Was a static on `EmptyCanvasHint`, which the three-door splash
    /// replaced. Two views read it now, so it belongs to the app.
    static var bundledSamples: [String] {
        guard let res = Bundle.main.resourceURL else { return [] }
        let dir = res.appendingPathComponent("fixtures/cif")
        let files = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "cif" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
    }

    static func presentOpenPanel() {
        let panel = NSOpenPanel()
        // EXACTLY WHAT THE APP CAN READ, taken from the reader itself.
        //
        // This listed `["cif", "bcif", "mmcif"]` by hand and said "Not
        // `.pdb`: there is no legacy-PDB reader in GAWP" -- true when
        // written, and the panel was the ONLY one of three places that was
        // honest about it. There is a PDB reader now, so the list is taken
        // from `StructureFile.readableExtensions` and the panel, the empty
        // state and the reader cannot disagree again.
        // STRUCTURES AND MAPS. The panel offered structures only, which was
        // honest while the app could not open a map and became a false claim
        // the moment it could — the same shape as the Info.plist declaring
        // `.cif` before any handler existed.
        panel.allowedContentTypes =
            (StructureFile.readableExtensions + MapFile.readableExtensions)
            .compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.message = "Choose a structure or a map to open"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        FileRequests.shared.toOpen = url
    }
}

/// **WHEN GAWP IS ASKING THE ON-DEVICE MODEL SOMETHING**, and how long the
/// last answer took.
///
/// **THIS IS NOT A SYSTEM ANE UTILISATION READING, and must not be presented
/// as one.** A sandboxed app cannot read the Neural Engine's load: there is
/// no public API, `powermetrics` needs root, and an IOKit probe is not
/// something the App Store ships. What GAWP knows exactly is when IT is
/// using the model — `OnDeviceTranslator` calls
/// `LanguageModelSession.respond`, and Apple runs that on the ANE — so the
/// meter reports GAWP's own demand and says so in its label. A meter that
/// invented a percentage would be the kind of plausible wrong answer R2
/// forbids, in a place nobody could check it.
///
/// **ITS OWN TYPE, AND `@Observable`, BECAUSE THE METER COULD NOT LIGHT.**
///
/// These four values lived on `FrameCounter`, which is a plain `final
/// class`. `MarginView` read them straight out of the singleton, so the
/// numbers were right and **nothing was subscribed to them**: SwiftUI
/// invalidates a view when something it observes changes, and a plain class
/// changes nothing it can see. The margin redraws when the SCRIPT changes,
/// and `askTheModel` sets no state before it awaits — so during the half
/// second the model is actually working, the one view that draws the bar was
/// never asked to draw again. By the time a statement ran and the margin did
/// redraw, the call was over and the activity had decayed.
///
/// Marc asked for "an ANE meter bar to show when the ANE is active". It was
/// in the view tree, reading the right numbers from the right call, and it
/// could not show the thing it was built to show: this project's signature
/// defect in its quietest form. Found 2026-11-29 by asking what would have
/// to be true for the bar to move.
///
/// `pulse` is why the DECAY is visible too. Observation delivers two events,
/// `began` and `ended`; the fall from 1 to 0 over 1.5 s is a function of the
/// clock and nothing would have asked the view to look at the clock again.
/// The decay task bumps `pulse` ten times a second until the bar is down,
/// and stops — no timer runs while GAWP is idle.
@MainActor
@Observable
final class ModelMeter {
    static let shared = ModelMeter()

    private(set) var callStarted: Date?
    private(set) var lastFinished: Date?
    private(set) var lastDuration: Double = 0
    private(set) var calls = 0
    /// Bumped by the decay task so the view re-reads `activity`. Its value
    /// means nothing; that it CHANGED is the whole point.
    private(set) var pulse = 0

    private var decay: Task<Void, Never>?

    /// 0 while idle, 1 while a request is in flight, decaying after it
    /// answers so a short call still registers on the eye. 1.5 s because a
    /// translation takes 0.3 to 1 s: without the tail the bar was full for
    /// one frame and gone.
    var activity: Double {
        if callStarted != nil { return 1 }
        guard let done = lastFinished else { return 0 }
        let since = Date().timeIntervalSince(done)
        return since >= Self.decaySeconds
            ? 0 : 1 - (since / Self.decaySeconds)
    }

    static let decaySeconds: Double = 1.5

    func began() {
        decay?.cancel()
        decay = nil
        callStarted = Date()
        calls += 1
    }

    func ended() {
        if let t = callStarted { lastDuration = Date().timeIntervalSince(t) }
        callStarted = nil
        lastFinished = Date()
        decay?.cancel()
        decay = Task { @MainActor [weak self] in
            // Ten a second for the length of the decay, then nothing. A
            // repeating timer left running would be a display link for a bar
            // that is not moving.
            for _ in 0..<Int(Self.decaySeconds * 10) + 1 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard let self, !Task.isCancelled else { return }
                self.pulse &+= 1
                if self.activity == 0 { return }
            }
        }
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
    /// **WHAT `nextDrawable()` COST, carried over from the render module.**
    ///
    /// `MetalLayerHost` measures it, because that is where the call is, and
    /// the renderer cannot reach this counter. Copied in per frame so the
    /// drag report can print a number alongside the main-actor spans it
    /// has been printing since the sixth explanation failed — every
    /// labelled span reads under 0.9 ms while the actor goes 48 ms without
    /// waking, and `BENCHMARKS.md`'s conclusion was that what is left is
    /// something the actor WAITS for. This is the only wait on that path
    /// that has never been timed.
    /// **WHY TIER C DID NOT RUN, for a report that prints a GPU number.**
    ///
    /// Measured 2026-12-16: `--frametest 3` on 1HHO reads 0.13 ms median
    /// against 1UBQ's 3.13 — a figure four times the size rendering
    /// twenty-five times cheaper. The reason is that 1HHO is NOT TRACED:
    /// the default load gives two copies of the structure and tier C does
    /// not draw an assembly, so the figure is rastered. The app says so in
    /// the margin and the CLI prints a paragraph about it; the frame report
    /// said nothing, and the absence of the `tier C … path traced live`
    /// line was the only clue.
    ///
    /// A GPU figure without the tier that produced it is not comparable
    /// with the one above it, which is what this exists to stop.
    /// `nonisolated(unsafe) static`, following `everHadWindow`: one of the
    /// two places that set it is off the main actor, and a one-word
    /// diagnostic string is not worth an actor hop on the frame path.
    nonisolated(unsafe) static var traceRefusal: String?
    /// Whether the SCRIPT asked for shadows, separately from whether the
    /// figure could have them. The two were one flag, and a report that
    /// said "the script did not ask" when the script plainly did sent its
    /// first reader to the wrong half of the condition — mine, for twenty
    /// minutes, on 2026-12-16.
    var askedForShadows = false
    var drawableWaitWorst: Double = 0
    var drawableWaitSlow = 0
    var drawableWaits = 0
    var drawableWaitTotal: Double = 0

    func tick() {
        if started == nil { started = Date() }
        frames += 1
        if recordingFrames {
            let now = CACurrentMediaTime()
            // **WHERE THE INTERVAL WENT: in the draw, or between draws.**
            // An 82 ms interval on 6VXX has survived six explanations, four
            // of them GPU passes that are each inside budget. These two
            // numbers are the split nobody had measured.
            if let end = lastDrawEnd {
                let idle = (now - end) * 1000
                if idle > worstBetweenDraws { worstBetweenDraws = idle }
            }
            frameStamps.append(now)
            lastDrawStart = now
        }
    }

    /// Called at the end of the draw closure; see its call site.
    func tock() {
        guard recordingFrames, let start = lastDrawStart else { return }
        let now = CACurrentMediaTime()
        let inDraw = (now - start) * 1000
        if inDraw > worstInDraw { worstInDraw = inDraw }
        lastDrawEnd = now
    }

    private var lastDrawStart: CFTimeInterval?
    private var lastDrawEnd: CFTimeInterval?
    /// The worst time spent inside one draw, and the worst gap between the
    /// end of one and the start of the next. Read by `--dragtest`.
    private(set) var worstInDraw = 0.0
    private(set) var worstBetweenDraws = 0.0

    /// **WHEN EACH FRAME WAS DRAWN, for `--dragtest`.**
    ///
    /// A frame RATE is a mean and a mean hides a hitch: sixty frames in a
    /// second can be fifty-nine at 14 ms and one at 170 ms, and that one is
    /// what a hand on the mouse calls jerky. So the drag harness keeps the
    /// stamps and reports the interval's median, 95th percentile and worst.
    /// Off in normal use, so a session does not grow an array for ever.
    /// **WHAT THE SESSION HOLDS, so the harness can ask whether a reset
    /// emptied it.** Written by `ShellView` once a frame beside the
    /// camera: the splash is shown when there is no structure, so these
    /// two are what "back to the splash, fresh session" means in state
    /// rather than in pixels. `--resettest` reads them either side of a
    /// real click on the link.
    /// **WHAT THE ENGINE IS HOLDING**, which is not the same question as
    /// what the session is holding — and the difference is a whole defect.
    /// The reset link emptied every piece of session state and left the
    /// molecule on the canvas, because the engine was never told. Every
    /// number `--resettest` read was already correct; only the photograph
    /// showed it. This is that photograph as a number.
    var canvasAtoms = 0
    var sessionHasStructure = false
    var sessionStatements = 0
    var sessionCards = 0
    var recordingFrames = false
    private(set) var frameStamps: [Double] = []
    /// Frames the RASTERISER drew, counted beside `tracedFrames` so that
    /// "it traced" and "it fell back" are two numbers that must add up.
    var rasterFrames = 0
    /// Of the traced frames, the ones that traced a NEW sample rather than
    /// re-presenting the held image. A held image under a moving camera is
    /// a frozen figure, and it would otherwise count as traced.
    var tracedNewFrames = 0
    /// How often the scene's GPU state was rebuilt and how often the
    /// tracer's acceleration structure was. Both should be once per
    /// STATEMENT; `--dragtest` found them running once per mouse event.
    ///
    /// `nonisolated(unsafe)` because `Engine` is not main-actor isolated in
    /// the type system although every call into it is on the main thread;
    /// these are counters read by one harness, not state anything acts on.
    nonisolated(unsafe) static var sceneBuilds = 0
    nonisolated(unsafe) static var tracerBuilds = 0
    /// Whether the figure on screen is one the viewport means to trace.
    var wantsTracing = false
    /// The drawable's pixel size at the last frame, to see the tier's
    /// resolution drop from outside.
    var drawableWidth = 0

    /// Accumulated samples at the moment the measurement ended.
    var settledSamples = 0
    /// Peer structures drawn over the current one, and their atoms.
    var composedPeers = 0
    var composedAtoms = 0
    /// Peers whose alignment rides as an instance transform.
    var composedAligned = 0
    /// Degrees the camera has been turned by `spin`.
    var degreesTurned = 0.0
    /// **WHERE THE CAMERA IS, FOR THE COMMAND BAR TO BE RELATIVE TO.**
    ///
    /// `zoom in` means a fifth closer (Marc, 2026-11-27), and the sentence
    /// written into the script is absolute — so the command bar has to know
    /// the current distance. The bar lives in `ShellView` and the camera in
    /// `CanvasWorkspace`, with no path between them.
    ///
    /// It rides here rather than through a SwiftUI binding on purpose: this
    /// is written from the draw closure, sixty times a second during a drag,
    /// and a `@State` write there would invalidate the view hierarchy on
    /// every frame of every orbit. `FrameCounter` is already the channel the
    /// renderer uses to tell the rest of the app what it just did.
    ///
    /// Nil until a frame has been drawn, which is what keeps `zoom in`
    /// refused in a binary with no camera — `gawp-cli translate`, and a
    /// `.gawp` file, where a relative step has nothing to be relative to.
    var cameraDistance: Double?

    /// **AND WHERE IT IS LOOKING, FOR `pan left`.**
    ///
    /// The same channel and the same reason as `cameraDistance` above: a
    /// relative pan is resolved into an absolute sentence, so the command
    /// bar has to know the target and the camera's own axes. Written from
    /// the draw closure; nil until a frame has been drawn, which is what
    /// keeps `pan left` refused where there is no camera.
    /// Where the camera's eye is, written once a frame beside the target.
    /// `--movetest` reads it to tell a window that moved under a still
    /// camera from a camera that turned under a hand that meant to move
    /// the window.
    /// How many times a REFINING traced image has been put on screen.
    /// `--dragtest` reads it across a settle: one per frame is the crawl
    /// Marc reported, and `RefinementSteps` makes it nine.
    var refinementsShown = 0
    var cameraEye: SIMD3<Float> = .zero
    var cameraTarget: SIMD3<Float>?
    var cameraRight: SIMD3<Float>?
    var cameraUp: SIMD3<Float>?
    /// `distance · tan(fov/2)` — what `Camera.pan` scales a drag by, so a
    /// typed pan and a dragged pan are the same motion in the same units.
    var cameraHalfHeight: Float?

    /// Frames produced by LIVE TIER C rather than by raster.
    ///
    /// Counted because "it is tracing now" is otherwise unfalsifiable from
    /// outside: a traced frame and a settled raster frame are both just a
    /// picture of the molecule, and the whole point of this renderer is that
    /// a picture is never taken as evidence of how it was made.
    var tracedFrames = 0

    // **THE MODEL'S ACTIVITY LIVES IN `ModelMeter`**, not here. It was
    // here, on a plain class, and the consequence is written out at
    // length over that type: nothing in SwiftUI subscribes to a plain
    // class, so the one view that draws it could not learn that a call
    // had started.

    /// GPU milliseconds per frame, as reported by the command buffer.
    private(set) var gpuSamples: [Double] = []
    func recordGPU(_ seconds: Double, samples: Int = 1) {
        guard seconds > 0 else { return }
        gpuSamples.append(seconds * 1000)
        recent.append(seconds * 1000)
        if recent.count > 30 { recent.removeFirst(recent.count - 30) }
        // **PER SAMPLE, because that is what the batch decision needs.**
        // A frame's cost is the batch's cost, and `traceBatch` is choosing
        // the batch — it has to divide by what the last frames carried or
        // it reads its own output as its input.
        //
        // **AND A FRAME THAT TRACED NOTHING IS NOT A DATA POINT.** Showing
        // the accumulated mean again costs a resolve and a present and no
        // samples at all; counting it as one would halve the measured cost
        // of a sample and the batch would be sized from a number no trace
        // ever produced.
        guard samples > 0 else { return }
        perSample.append(seconds * 1000 / Double(samples))
        if perSample.count > 30 {
            perSample.removeFirst(perSample.count - 30)
        }
        Self.costPerSample = recentCostPerSample
        // **AND HOW MANY SAMPLES THOSE MILLISECONDS BOUGHT.**
        //
        // Without this the meter divides a traced batch by one display
        // frame and reports the result as a budget miss. 1ATP's default
        // view — cartoon WITH SHADOWS, so tier C traces it once the camera
        // stops — read "50.2 of 16.7 ms" with every cell of the bar lit
        // red, on a scene that is behaving exactly as designed: it traces
        // when still and rasters when moving. The same structure shown as
        // a surface, which tier C declines to trace, read 12.5.
        //
        // An instrument that calls the app three times over budget for
        // doing the thing it was built to do is worse than no instrument,
        // because it is the number anybody judging §9 would read first.
        // **ZERO ALREADY MEANT "THIS FRAME DID NOT TRACE".** The two
        // raster sinks pass 0 and the traced one passes its sample count,
        // so the series can be split without a new channel.
        if samples == 0 {
            rasterRecent.append(seconds * 1000)
            if rasterRecent.count > 30 {
                rasterRecent.removeFirst(rasterRecent.count - 30)
            }
        } else {
            tracedRecent.append(seconds * 1000)
            if tracedRecent.count > 30 {
                tracedRecent.removeFirst(tracedRecent.count - 30)
            }
        }
    }

    private var rasterRecent: [Double] = []
    private var tracedRecent: [Double] = []

    private static func median(_ xs: [Double]) -> Double {
        guard !xs.isEmpty else { return 0 }
        let s = xs.sorted()
        return s[s.count / 2]
    }

    /// **WHAT §9's BUDGET IS ABOUT: the frames drawn while the camera
    /// moves.** Tier C's settle is deliberately slower and happens when it
    /// has stopped; averaging the two produced "50.2 of 16.7 ms" on a
    /// scene behaving exactly as designed.
    var recentRasterMedian: Double { Self.median(rasterRecent) }

    /// One accumulation sample, when the figure is settling. Zero when
    /// nothing is tracing.
    var recentTracedMedian: Double { Self.median(tracedRecent) }

    private var perSample: [Double] = []

    /// The median cost of ONE traced sample over the last thirty frames,
    /// in milliseconds. 0 when nothing has been traced yet, which callers
    /// read as "no measurement, use the fixed limit".
    var recentCostPerSample: Double {
        guard !perSample.isEmpty else { return 0 }
        let s = perSample.sorted()
        return s[s.count / 2]
    }

    /// **THE SAME NUMBER, READABLE WHERE THE DECISION IS MADE.**
    ///
    /// `traceBatch` is nonisolated and `FrameCounter` is on the main actor,
    /// so the batch cannot ask for the measurement directly. Published here
    /// the way `gpuTimeSink` already is: written on the main actor as each
    /// frame is recorded, read wherever. A torn or one-frame-stale `Double`
    /// changes a batch size by one and nothing else — it is not a fact
    /// anything is checked against.
    nonisolated(unsafe) static var costPerSample: Double = 0

    /// **THE LAST THIRTY FRAMES, for a decision that must be made DURING a
    /// drag rather than after it.**
    ///
    /// `gpuSamples` grows for the life of the process, so its median is the
    /// whole session and answers "was this run within budget", not "is this
    /// drag within budget right now". A drag that has begun to miss frames
    /// has to be noticed while the hand is still moving.
    private var recent: [Double] = []

    /// The median of those, or 0 before there are any.
    var recentGPUMedian: Double {
        guard !recent.isEmpty else { return 0 }
        let s = recent.sorted()
        return s[s.count / 2]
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
/// The ligand's interaction profile, kept against the structure revision
/// it was computed for. See `ShellView.marginInteractions`.
final class InteractionCache {
    var revision = -1
    var kinds: [Interactions.Kind] = []
    /// **THE RAMACHANDRAN TAB'S POINTS, cached on the same revision.**
    /// `RamachandranPlot.place` walks every residue and computes two
    /// dihedrals each, and `body` runs on every draw; the ⌘R overlay
    /// keeps its own copy in its own view and the margin cannot reach it.
    var rama: [RamachandranPlot.Placed] = []
    var ramaRevision = -1
    /// The ligand ranking, which walks every non-polymer atom against
    /// every polymer atom and is far too slow to repeat on every draw.
    var ligands: [LigandChoice.Candidate] = []
    var ligandRevision = -1
}

struct ShellView: View {
    @State private var workspace: Workspace = .canvas
    @State private var contents = SessionContents()
    /// Every measurement the script has produced, newest last.
    ///
    /// `INTERFACE.md` §8's Sheet workspace is a spreadsheet of measurements,
    /// and it was unreachable: the tab appears only when `tableRowCount > 0`
    /// and nothing ever set it, because **the app could not measure at all**.
    /// `LoadDefaults.evaluate` — the one piece that turns a `measure`
    /// statement into a number — lived inside `gawp-cli`, an executable no
    /// other target can import.
    @State private var measurements: [MeasureResult] = []
    /// Every outbound request this session made or refused. §1.2's panel is
    /// built on it; for now it is what the fetch receipts are drawn from.
    @State private var ledger = EgressLedger()
    /// **Layer ④ — what the user asserted**, in order.
    ///
    /// `ANNOTATION.md` §2 calls these the most valuable annotations a
    /// structural biologist has, because nobody else can recompute them. The
    /// verb, the model and the freezing rules all existed and the app built
    /// none of them, so `annotate the triad as the nucleophile elbow` wrote a
    /// card and was invisible everywhere else.
    @State private var assertions: [AssertedAnnotation] = []
    /// **WHAT THE STRUCTURE SAYS ABOUT ITSELF**, computed on load:
    /// disulphides, metal sites, ligand sites, motifs, modified residues
    /// and chain breaks.
    ///
    /// Held rather than recomputed because three surfaces read it — the
    /// margin's "what is here" list, the sequence panel's sites row, and
    /// (since 2026-11-25) the figure itself.
    @State private var derivedSites: [DerivedAnnotation] = []
    /// Accession completions for whatever is being typed after `load`.
    @State private var completions: [AccessionSuggester.Suggestion] = []
    /// The in-flight remote lookup, cancelled the moment another key lands.
    @State private var completionTask: Task<Void, Never>?
    /// Which model the Timeline is showing, 1-based as the file numbers them.
    @State private var currentModel = 1
    /// Which dichromacy the VIEWPORT is simulating, if any.
    ///
    /// `STYLE.md` §9's toggle. A lens over the viewport, not a change to the
    /// figure: it writes no script line and never reaches an export, for the
    /// same reason orbiting the camera writes none. An exported file that had
    /// been quietly simulated would carry colours nobody chose.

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
    /// The structure as the FILE has it, before any `mutate` line. See
    /// `applyMutations`.
    @State private var pristine: Structure?
    /// Bumped whenever the ATOMS change — a load, or a mutation. The
    /// viewport keys its upload on this rather than on the structure's id,
    /// which a mutation does not change. See the `onChange` that reads it.
    @State private var structureRevision = 0
    /// See `marginInteractions`. A reference, so filling it from inside
    /// `body` is not a state change and cannot ask for another `body`.
    @State private var interactionCache = InteractionCache()

    // **THE LIGAND CARD'S STATE.** Marc's fifth margin tab. The ranking
    // is local and instant; the dictionary entry it draws from is a
    // fetch, because bond orders and aromatic flags are not in a
    // coordinate file and both TPSA and cLogP need them.
    /// Which candidate the card is showing, as an index into the ranking.
    @State private var ligandIndex = 0
    /// The dictionary entries fetched so far, by component code.
    @State private var ligandEntries: [String: ChemComponent] = [:]
    /// Codes whose fetch failed, with the reason, so the card says what
    /// happened instead of sitting blank. **A PENDING THAT NEVER SETTLES
    /// IS THE SAME BUG AS A BLANK PANE** — see `fetchUniProtAnnotations`.
    @State private var ligandFailures: [String: String] = [:]
    /// Codes currently being fetched, so a redraw does not ask twice.
    @State private var ligandAsking: Set<String> = []

    // **THE MATRIX TAB'S TWO SOURCES.** Marc, 2026-12-02: *"Aligned
    // residue vs Scored residue matrix plot from alphafold.com for
    // modeled structures, for experimental structures, this will display
    // RSRZ vs residue"*. Two different files from two different hosts,
    // and which one is asked for is decided by the structure's own
    // method rather than guessed.
    @State private var paeMatrix: PredictedAlignedError?
    @State private var validation: ValidationReport?
    /// Why neither arrived, if neither did. **Never nil-and-silent.**
    @State private var matrixFailure: String?

    /// **THE CHAT TAB'S EXCHANGES.** Marc's first tab. Kept here rather
    /// than in the view because an answer is a fact about the session,
    /// not about how the margin happens to be drawn.
    @State private var chatLog: [ChatExchange] = []
    @State private var chatCounter = 0

    /// **WHAT A SNAPSHOT SHOWS, when the live state has not been filled in.**
    ///
    /// A `--screenshot` render goes through `ImageRenderer`, so `onAppear`
    /// never fires and nothing ever loads: every chrome shot this project
    /// has taken showed a shell with a figure pasted into it and no sequence
    /// panel, no state header and no sites row. Those are the surfaces being
    /// reviewed from screenshots, and none of them had ever appeared in one
    /// — which is how a ruler that selected the wrong residue survived.
    ///
    /// Read at BODY time rather than as a `@State` default, which is what I
    /// tried first and what did not work: the window group constructs a
    /// `ShellView` before `applicationDidFinishLaunching` sets the statics,
    /// so the default had already been captured as nil. A computed fallback
    /// has no ordering to get wrong.
    ///
    /// The live value always wins, so this is invisible in the running app.
    /// The loaded structure's name, with the snapshot's fallback. See
    /// `shownStructure`, which has the same shape and the same reason.
    private var shownName: String? {
        if let structureName { return structureName }
        guard GAWPApp.isRenderingSnapshot,
              GAWPApp.snapshotStructure != nil else { return nil }
        return GAWPApp.snapshotScript?.compactMap { line -> String? in
            guard let st = try? Canon.parse(line), st.verb == .load,
                  let o = st.object else { return nil }
            return URL(fileURLWithPath: o.text).deletingPathExtension()
                .lastPathComponent.uppercased()
        }.first ?? "STRUCTURE"
    }

    private var shownStructure: Structure? {
        structure ?? (GAWPApp.isRenderingSnapshot
                      ? GAWPApp.snapshotStructure : nil)
    }
    private var shownRibbon: AnnotationRibbon? {
        if let ribbon { return ribbon }
        guard GAWPApp.isRenderingSnapshot,
              let s = GAWPApp.snapshotStructure else { return nil }
        return Self.ribbon(for: s)
    }
    /// **THE SITES A SNAPSHOT CAN SEE**, the same shape as `shownRibbon`
    /// above and for the same reason: `derivedSites` is `@State` filled by
    /// the load path, and an `ImageRenderer` pass never runs it.
    ///
    /// **WITHOUT THIS THE ONE LINE COULD ONLY EVER REACH ITS STRUCTURE
    /// LEVEL IN A CHROME RENDER** — no `Sites ▾`, and with the selection
    /// below no verbs either. So the surface that replaced five others was
    /// being reviewed from images that could show a third of it, by the
    /// instrument this project uses to look at its own interface. Found on
    /// 2026-11-26 by rendering a store shot to check something else and
    /// seeing the capsule with no line above it at all.
    ///
    /// It also made `StoreShotTests`' menu rule unreachable: the menus it
    /// guards against rasterising as placeholders were never drawn in a
    /// snapshot, so neither the defect nor the fix could show up in an
    /// image. Recomputed rather than cached because a snapshot renders once.
    private var shownSites: [DerivedAnnotation] {
        if !derivedSites.isEmpty { return derivedSites }
        guard GAWPApp.isRenderingSnapshot,
              let s = GAWPApp.snapshotStructure else { return [] }
        return DerivedAnnotations.all(in: s)
    }
    private var shownScene: SceneState {
        if !scene.scene.script.isEmpty { return scene.scene }
        return GAWPApp.isRenderingSnapshot
            ? (GAWPApp.snapshotScene?.scene ?? scene.scene) : scene.scene
    }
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

    /// `--script <file>` runs each line through `submit(_:)` and exits.
    private var scriptPath: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--script"), i + 1 < args.count
        else { return nil }
        return args[i + 1]
    }

    /// Runs a script through the APP's command path, reporting each line's
    /// effect on the scene, then exits with the number of lines that did
    /// nothing.
    ///
    /// The effect measured is the SCENE, not the parse: a statement can
    /// parse perfectly and leave the app unchanged, which is the defect
    /// shape this exists to catch.
    @MainActor
    private func runScriptFile(_ path: String) {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            FileHandle.standardError.write(Data("cannot read \(path)\n".utf8))
            exit(2)
        }
        var inert: [String] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let before = sceneFingerprint()
            let effectsBefore = scene.scene.effects.count
            let cardsBefore = cards.count
            let mutationsBefore = scene.mutations
            let probe = CommandLayer.compile(
                line, known: Set(scene.scene.names.keys),
                cameraDistance: FrameCounter.shared.cameraDistance)
            submit(line)
            let after = sceneFingerprint()
            let changed = before != after
            // **THE QUIET FAILURE, which had no reporter at all.**
            //
            // A statement that records an effect and touches ZERO atoms is
            // the case this harness exists for: `colour the mutant by chain`
            // with no mutant loaded writes its line, changes the colour map
            // and paints nothing. It reports `applied`, truthfully, and the
            // figure is unchanged.
            //
            // A `"  \(n) atoms"` string was assembled here for exactly that
            // and then never printed. The compiler said so -- "initialization
            // of immutable value was never used" -- in a build that prints
            // dozens of warnings, so the case it was built to catch went
            // unreported for the harness's whole life. The COUNT belongs in
            // the report's own field, where the CLI puts its own and the two
            // are compared; what belongs here is the zero.
            let eff = scene.scene.effects
            var affectedNothing = false
            if eff.count > effectsBefore,
               let n = eff[effectsBefore...].last?.atomsAffected {
                affectedNothing = n == 0
            } else if eff.count == effectsBefore,
                      let st = try? Canon.parse(line),
                      st.object != nil,
                      !st.verb.objectIsNotAnAtomSelection,
                      st.verb != .load {
                // **AND A STATEMENT THAT RECORDED NO EFFECT AT ALL, which
                // this could not see.** Both branches above need an effect
                // to exist before they can call its count zero, so the
                // quietest failure of the three — a statement that touched
                // the scene nowhere and left no trace to count — fell
                // through as "fine".
                //
                // It is how `show the protein as cartoon` in an empty window
                // reported `applied` and was tallied in the ZERO of "0
                // statement(s) changed nothing and said nothing", by the one
                // instrument built to catch exactly that. Found 2026-11-28;
                // V1_4 §6 has the run.
                //
                // `nil` is not `0`: nobody counted, which is a different
                // thing from counting nothing, and the harness now says so
                // rather than assuming the better of the two.
                affectedNothing = true
            }
            // **TWO SIGNALS, REPORTED SEPARATELY, because collapsing them
            // into one verdict made the instrument lie twice.**
            //
            // Several verbs change nothing in the scene and report by SAYING
            // something: `compute`, `annotate`, `compare` and `re-resolve`
            // all call `note(…)`, which writes a card. Judging only the
            // scene called those four dead. Adding the card COUNT to the
            // fingerprint then called everything alive, because a card is
            // written per statement.
            //
            // So the scene verdict stays narrow and honest, and whatever the
            // app SAID is printed beside it. A line that changes no scene
            // state and says nothing is the real suspect; one that says
            // something specific is working in the way that verb works.
            // EVERY card the statement added, not the last one. The last
            // is always the generic "Applied" echo, which masked the
            // informative card behind it: `compute the solvent accessible
            // surface` reported "Applied" and the area went unseen.
            // **AND A PROBLEM IS THE APP SPEAKING TOO.** This read `.note`
            // alone, so a statement answered with `No style sheet called
            // Nonexistent.` -- an `.error` card, shown at the top of the
            // line, dismissible -- was reported `silent` and counted in the
            // closing "changed nothing and said nothing" tally, which is the
            // suspect class this harness exists to narrow. Ten call sites
            // moved from `note` to `problem` on 2026-11-26 and every one of
            // them would have started reading as a silent failure here.
            let said = cards.count > cardsBefore
                ? cards[cardsBefore...].compactMap { card -> String? in
                      switch card.body {
                      case .note(let t): return t == "Applied" ? nil : t
                      case .error(let t): return t
                      case .refusal, .question, .effects: return nil
                      }
                  }.joined(separator: " / ")
                : ""
            // **AND THE ECHO'S PROBLEM**, which is a THIRD way the app
            // answers and the one a refusal uses. Without it a line that the
            // app refuses out loud -- "Not understood" shown in the status
            // overlay -- was reported here as changing nothing and saying
            // nothing, which reads as a silent failure when it is a loud
            // one. Three channels, three readings; a harness that watches
            // two of them is wrong about the third.
            // READ BEFORE `submit`, because `run()` clears `pending` when it
            // finishes -- so by the time the statement had been submitted
            // the refusal had already been thrown away, and a line the app
            // refuses OUT LOUD was reported here as silent. Compiling a
            // second time is free and has no side effects.
            // **A LINE `submit` RESOLVES ITSELF IS NOT A REFUSAL.**
            //
            // `undo`, `redo` and `pan left` are handled before the parser,
            // so compiling them here — which is how this harness diagnoses
            // a line — reported "not understood" for a line that was
            // applied. Measured on the real app: `pan left` wrote `pan the
            // view to -4.4 0 0` and this printed a refusal beside it.
            let resolvedHere = CommandLayer.typedAction(line) != nil
            let diagnosed: String = switch probe.problem {
            // The parser's own sentence, not just the line back. See
            // `describe(_:)` — the reason is recoverable by re-parsing.
            case .notUnderstood(let t):
                "not understood: \(EchoView.reason(for: t) ?? t)"
            case .question(let t):      "asked: \(t)"
            case .refused(let t):       "refused: \(t)"
            // **`help` IS NOT A REFUSAL, and putting its text here made
            // it one.** This string decides the outcome three lines below:
            // anything non-empty is reported `refused`. Help writes a
            // card, so leaving it empty lets the verdict fall through to
            // `said`, which is what it is. Measured on the first run
            // through the app: `refused help`.
            case .answered:             ""
            case nil:                   ""
            }
            let refused = resolvedHere ? "" : diagnosed
            // **THE SHARED REPORT FORMAT**, so `scripts/parity.sh` can diff
            // this against `gawp-cli script` instead of comparing two
            // different kinds of prose. See `ScriptReport`.
            // **`applied` MEANS JOURNALLED, in both binaries.**
            //
            // The app's own fingerprint is finer -- it watches the scene's
            // observable state -- and the CLI counts a line reaching the
            // journal. Those differ legitimately: `load 1ubq` already
            // applies the cartoon default, so an explicit `show the protein
            // as cartoon` is journalled by both and changes observable state
            // in neither. Comparing the two definitions reported that as a
            // divergence on the very first script, which is how a parity
            // check becomes noise and then becomes ignored.
            //
            // So the shared word means the shared thing: the statement was
            // accepted and recorded. Every divergence this harness exists to
            // catch -- `with shadows` drawing nothing, `align` not applying,
            // `load … as the mutant` loading nothing -- is a statement one
            // binary journalled and the other dropped.
            //
            // The finer reading is not lost: `changed` still decides between
            // `said` and `silent` for a statement neither binary journalled.
            //
            // **IT DID NOT, UNTIL 2026-11-25.** `changed` was computed and
            // never read, so a statement that moved the scene without
            // journalling and without saying anything was filed as `silent`
            // and listed in the "changed nothing and said nothing" tally at
            // the end -- the suspect class, polluted with statements that
            // demonstrably changed something. The comment above was the only
            // place the behaviour existed. `.silent` is not compared against
            // the CLI (see `ScriptReport.divergences`, which compares
            // `applied` alone), so this changes what a reader is told and
            // not what the two binaries are held to.
            let journalled = scene.mutations > mutationsBefore
            // **`recorded` WHEN NOTHING WAS TOUCHED.** Marc's decision of
            // 2026-11-28: `applied` meant both "in the script" and "changed
            // the figure", and those come apart in an empty window, where
            // `applied show the protein as cartoon` was true of the script
            // and false of the picture. Same parity class — see
            // `ScriptReport.Line.applied` — so the binaries are held to what
            // they were, and a reader is told which of the two happened.
            let touchedNothing = affectedNothing || structure == nil
            let outcome: ScriptReport.Outcome =
                journalled ? (touchedNothing ? .recorded : .applied)
                : !refused.isEmpty ? .refused
                : (!said.isEmpty || changed) ? .said
                : .silent
            // **THE CANONICAL RENDER, not the line as typed.**
            //
            // The CLI reports `statement.render()`. Reporting the raw input
            // here made the two disagree about `select residues 10 to 20 of
            // chain A`, which the grammar renders as `… residues FROM 10 to
            // 20 …` -- a difference in my own harness that looked exactly
            // like a product divergence on its first real run. Comparing
            // what each binary CALLS the statement, rather than what each
            // was handed, is the only version of this that measures the
            // binaries instead of the input.
            let parsed = probe.lines.first.flatMap { try? Canon.parse($0) }
                ?? (try? Canon.parse(line))
            print(ScriptReport.Line(outcome: outcome,
                                    statement: parsed?.render() ?? line,
                                    atoms: atomsAffected(by: parsed)).rendered)
            // The explanation, on its own line and NOT part of the report.
            // `parity.sh` greps only the four outcome words, so this is
            // visible to a reader and invisible to the comparison -- which
            // is the right split: what a binary SAID is for people, and what
            // it DID is what the two must agree on.
            //
            // **AND A REFUSAL IS AN EXPLANATION TOO.** This printed `said`
            // and dropped `refused`, so a refused line reported the word
            // `refused` and no reason -- in a harness whose whole purpose is
            // to make the app and the CLI explain themselves the same way.
            // Two bindings assembling `said:` and `refused:` prefixes were
            // built here and never printed, which is how the gap stayed
            // invisible: the compiler's "never used" warning was the only
            // thing reporting it, in a build that prints dozens.
            // **AND WHAT THE ONE LINE NOW SAYS, which is the only one of
            // these a user can actually read.**
            //
            // `said` is assembled from CARDS, which is the app's record of
            // what it decided to say. Between 2026-11-25 and 2026-11-26 the
            // record and the screen were different things: the status
            // overlay that drew `.note` cards was deleted and `ResultCard`
            // was left composed by nothing, so a note was recorded, reported
            // here as `said`, and shown nowhere. A harness that reads the
            // record and calls it speech cannot see that.
            //
            // So the line is printed beside it. The two disagreeing is the
            // signal: a statement the app records as having said something
            // while the line says nothing is a message with no surface.
            let onScreen = overlayLine.map {
                "\($0.level) · \($0.subject)"
                + ($0.detail.isEmpty ? "" : " · \($0.detail)")
            } ?? "(the line says nothing)"
            let explanation = [said, refused,
                               affectedNothing ? "AFFECTED NO ATOMS" : ""]
                .filter { !$0.isEmpty }.joined(separator: " / ")
            if !explanation.isEmpty {
                print("           \(explanation.prefix(100))")
            }
            print("           line: \(onScreen.prefix(100))")
            if outcome == .silent { inert.append(line) }
        }
        print("script    \(inert.count) statement(s) changed nothing and said nothing")
        // **AND THE FIGURE, so the two binaries can be compared on what they
        // DRAW and not only on what they say they did.**
        //
        // `ScriptReport` compares whether a statement reached the scene.
        // Two binaries could agree on every line and still render
        // differently -- a style applied to the wrong selection, a colour
        // ramp scaled differently, a ribbon built from different samples --
        // and nothing would notice. This is the other half.
        //
        // Rendered through `SceneRenderer` and `ImpostorRenderer` at the
        // export sampling, which is the path the app's own ⌘E uses, so what
        // is compared is the figure a user would get.
        // THE GEOMETRY, always: it costs one scene build and it is the
        // thing the two binaries must agree about.
        if let g = try? scriptGeometry() { print(g.rendered) }
        if let i = CommandLine.arguments.firstIndex(of: "--out"),
           i + 1 < CommandLine.arguments.count {
            let path = CommandLine.arguments[i + 1]
            do {
                try writeScriptFigure(to: path)
                print("figure    wrote \(path)")
            } catch {
                FileHandle.standardError.write(
                    Data("figure    could not render: \(error)\n".utf8))
                exit(2)
            }
        }
        exit(inert.isEmpty ? 0 : 1)
    }

    enum FigureWriteFailure: Error, CustomStringConvertible {
        case cannotRender
        var description: String {
            "no structure is loaded, or the renderer refused the scene"
        }
    }

    /// What the script built, for comparison with the other binary.
    @MainActor
    private func scriptGeometry() throws -> ScriptReport.Geometry {
        guard let s = structure else { throw FigureWriteFailure.cannotRender }
        let renderer = try ImpostorRenderer()
        let built = try SceneRenderer.build(
            scene: scene.scene, structure: s, device: renderer.device,
            surfaces: .mesh, selfName: structureName, peers: structures,
            notify: { _ in })
        let n = built.geometry.atomCount
        var visible = 0
        var seen = Set<UInt8>()
        let col = built.geometry.colourIndex.contents()
            .bindMemory(to: UInt8.self, capacity: max(n, 1))
        for i in 0..<n where built.geometry.isVisible(i) {
            visible += 1
            seen.insert(col[i])
        }
        // THE PEERS TOO, mirroring `composePeers`: which structure is
        // primary differs between the binaries, so the figure's TOTAL is
        // the comparable number.
        var composed = 0
        var ribbon = (built.ribbon?.indexCount ?? 0) / 3
        let currentKey = (structureName ?? "").lowercased()
        for name in memberOrder where name.lowercased() != currentKey {
            // `.structure` on the PlacedStructure: the set stores each
            // member with its placement, and the geometry is built from the
            // structure inside it.
            guard let peer = structures.structure(name)?.structure,
                  // THE SAME ARGUMENTS THE CLI'S PEER BUILD USES. Passing
                  // `peers:` here and not there made the peer resolve its
                  // styles differently, so the app counted 0 visible atoms
                  // where the CLI counted 683 -- a difference in my two
                  // call sites reported as a difference between the
                  // binaries.
                  let peerBuilt = try? SceneRenderer.build(
                    scene: scene.scene, structure: peer,
                    device: renderer.device, surfaces: .mesh,
                    selfName: name, notify: { _ in })
            else { continue }
            // EVERY NUMBER IS A TOTAL over primary AND peers. The two
            // binaries disagree about which member is primary after a
            // second `load`, so a per-primary count compares different
            // structures and reports bookkeeping as a difference in what
            // was drawn: the multi-structure script said "visible: app 81,
            // cli 58" for two figures containing the same atoms.
            let pn = peerBuilt.geometry.atomCount
            composed += pn
            ribbon += (peerBuilt.ribbon?.indexCount ?? 0) / 3
            let pc = peerBuilt.geometry.colourIndex.contents()
                .bindMemory(to: UInt8.self, capacity: max(pn, 1))
            for i in 0..<pn where peerBuilt.geometry.isVisible(i) {
                visible += 1
                seen.insert(pc[i])
            }
        }
        return ScriptReport.Geometry(
            atoms: n, visible: visible,
            ribbonTriangles: ribbon,
            colours: seen.count, composedAtoms: composed)
    }

    /// Renders the script's figure the way ⌘E would, for parity.
    ///
    /// SAME SIZE AND SAMPLING AS THE CLI'S `--export slide`, because a
    /// comparison between two figures drawn at different resolutions
    /// measures the resolutions.
    @MainActor
    private func writeScriptFigure(to path: String) throws {
        guard let s = structure else { throw FigureWriteFailure.cannotRender }
        let renderer = try ImpostorRenderer()
        let built = try SceneRenderer.build(
            scene: scene.scene, structure: s, device: renderer.device,
            surfaces: .mesh, selfName: structureName, peers: structures,
            notify: { _ in })
        var camera = Camera()
        camera.frame(points: built.framingPoints, aspect: 4.0 / 3.0)
        // As above: the band only where the surface owns the buffer.
        renderer.seamBand = built.surfaceInRibbon
            ? InterleavedMesh.seamBand : 0
        defer { renderer.seamBand = 0 }
        let frame = try renderer.render(
            geometry: built.geometry, bonds: built.bonds,
            ribbon: built.ribbon, instances: built.instances,
            // 1500x1125 IS `--export slide`'s own size, at 4:3 to match the
            // camera's aspect above. A comparison between two figures drawn
            // at different resolutions measures the resolutions.
            camera: camera, width: 1500, height: 1125,
            clear: MTLClearColor(red: 1, green: 1, blue: 1, alpha: 1),
            samples: ExportSampling.settle,
            transparent: built.transparentSurface.map {
                ($0, built.surfaceAlpha)
            })
        let image = try FigureImage.make(rgba: frame.colour,
                                         width: frame.width,
                                         height: frame.height)
        guard let dest = CGImageDestinationCreateWithURL(
            URL(fileURLWithPath: path) as CFURL,
            UTType.png.identifier as CFString, 1, nil) else {
            throw FigureWriteFailure.cannotRender
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw FigureWriteFailure.cannotRender
        }
    }

    /// Everything about the scene a statement could legitimately change.
    ///
    /// Deliberately COARSE and deliberately wide: a fingerprint that misses a
    /// dimension reports a working statement as inert, and one that includes
    /// a clock reports every statement as working.
    @MainActor
    private func sceneFingerprint() -> String {
        let s = scene.scene
        // `mutations` ALONE IS NOT ENOUGH. It counts applications, so a
        // statement the journal accepts and the app then fails to act on
        // still increments it. The rest of this names what a user would
        // actually see change, so "nothing happened" means nothing happened.
        // **NOT `script.count`, AND NOT `mutations`.**
        //
        // Both increment for every statement the journal accepts, so a
        // fingerprint containing either reports EVERY line as having done
        // something -- including a line that parses, is recorded, and
        // changes nothing a user could see. The first version of this
        // included both and duly reported all twenty verbs working, which is
        // precisely the guard that cannot fail this project keeps finding.
        //
        // What is left is what a user would notice changing.
        return [
            // NOT `effects.count` EITHER: `effects` is a LOG, appended once
            // per applied statement, so including it made every line look
            // like it had done something. The control that caught it is the
            // cheapest one available -- run an identical statement twice and
            // see whether the second reports INERT. It did not.
            // **EVERY FIELD OF `SceneState` EXCEPT THE THREE THAT GROW PER
            // STATEMENT**, plus the app state the scene does not hold.
            //
            // The first version listed the handful I happened to think of,
            // and reported `hide water`, `align`, `compute` and six others
            // as doing nothing -- because `hidden`, `alignments` and the
            // compute results were simply not in it. A fingerprint with a
            // blind spot does not report "I cannot see this"; it reports
            // "nothing happened", which is a confident wrong answer about
            // whether a feature works.
            "\(s.styles)", "\(s.colours)", "\(s.hidden)",
            "\(s.labelled)", "\(s.labelEachResidue)",
            "\(s.carbonColour)", "\(s.rankingBy)",
            "\(s.decorations)", "\(s.transparency)",
            "\(s.materials)", "\(s.colourSchemes)",
            "\(s.colourRanges)", "\(s.carve.keys.sorted())",
            "\(String(describing: s.selected))",
            "\(String(describing: s.lastSelection))",
            "\(s.names.keys.sorted())",
            // **AND WHETHER A MAP IS ACTUALLY LOADED, 2026-12-12.**
            //
            // This read the scene's map FLAGS and not the app's map. When
            // `show the electron density` began fetching its own map, the
            // sentence set `mapShown` first and the bytes arrived a second
            // later — by which time every component of this signature was
            // already what it is now, so the cached scene was reused and
            // the mesh was never built. The status bar said "2mFo-DFc map
            // for 1ATP from PDBe · 72×72×80 grid" over a viewport with no
            // density in it.
            //
            // The comment four lines above this one is about exactly this
            // failure mode: "a fingerprint with a blind spot does not
            // report 'I cannot see this'; it reports 'nothing happened'".
            // The map was the blind spot.
            "map\(s.mapShown)\(s.mapSigma)\(s.mapSharpenB)",
            "mapdata\(volumeMap?.sigma ?? -1)\(volumeMap?.columns ?? 0)",
            "mapkind\(String(describing: fetchedMapKind))",
            "slice\(String(describing: s.mapSliceThrough))",
            "rama\(s.ramachandranShown)",
            // App state the scene does not carry.
            "meas\(measurements.count)",
            "spin\(String(describing: spinAxis))",
            "align\(alignments.keys.sorted())",
            "members\(memberOrder)",
            "\(String(describing: structureName))",
        ].joined(separator: "|")
    }

    /// `--frametest <seconds>` measures the frame driver and exits.
    private var frametestSeconds: Double? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--frametest"), i + 1 < args.count
        else { return nil }
        return Double(args[i + 1])
    }

    private func runFrameTest(for seconds: Double) {
        ImpostorRenderer.gpuTimeSink = { t, n in
            Task { @MainActor in FrameCounter.shared.recordGPU(t, samples: n) }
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
                // The sentence is appended, NOT interpolated into the
                // format string: it contains a literal `%` and
                // `String(format:)` read it as a conversion, eating an
                // argument and printing `7012335450167f this 60 Hz`.
                // **WHICH BUDGET, decided by what was actually drawn.**
                // `--frametest` posts no input, so a figure that traces
                // every frame here is a RESTING traced frame and is held
                // to `FrameBudget.resting` — the whole panel frame — per
                // Marc's ruling of 2026-12-16. A figure that rasterised,
                // or that traced only some frames, is held to the 70%
                // interactive number as before. Reporting a resting frame
                // against the interactive budget is what made
                // RELEASE_REVIEW claim 60.0-60.5 fps for 24 days.
                let traced = FrameCounter.shared.tracedFrames
                let atRest = traced > 0 && traced >= n
                let budget = atRest ? FrameBudget.restingSentence
                                    : FrameBudget.sentence
                print(String(format: "gpu       %.2f ms median, %.2f ms p95 ",
                             median, p95)
                      + "(\(budget))")
                if atRest {
                    // The gate reads this line. It is deliberately NOT the
                    // p95: see `FrameBudget.resting` for why a p95 that
                    // moves in whole vsync intervals is not a budget.
                    let m = String(format: "%.2f", median)
                    let b = String(format: "%.1f", FrameBudget.resting.ms)
                    print("resting   \(traced) of \(n) frames traced, "
                          + "median \(m) ms against \(b) ms")
                }
            }
            print(String(format: "frames %d in %.1fs  (%.1f fps), %d atoms",
                         n, seconds, rate, atoms))
            // **WHAT `nextDrawable()` COST, printed here as well as in the
            // drag report, because this stage runs when the drag one
            // cannot.** The drag harness needs to post clicks and a locked
            // screen refuses them; this needs only a window. So the one
            // wait on the frame path that has never been timed can be read
            // without waiting for someone to unlock a Mac.
            //
            // It is a BASELINE and not the release hitch: this is steady
            // drawing with no gesture in it. What it answers is whether the
            // call blocks at all on this machine, which decides whether
            // "the actor is waiting for a drawable" is a live explanation
            // or a dead one.
            let fc = FrameCounter.shared
            if fc.drawableWaits > 0 {
                print(String(format:
                    "drawable  %.1f ms worst, %.2f ms mean over %d "
                    + "acquisitions, %d over half a 60 Hz frame",
                    fc.drawableWaitWorst,
                    fc.drawableWaitTotal / Double(fc.drawableWaits),
                    fc.drawableWaits, fc.drawableWaitSlow))
            }
            let traced = FrameCounter.shared.tracedFrames
            if traced > 0 {
                print("tier C    \(traced) of \(n) frames path traced live")
            } else if let why = FrameCounter.traceRefusal {
                // **A GPU NUMBER WITHOUT ITS TIER IS NOT COMPARABLE.** See
                // `FrameCounter.traceRefusal`: 1HHO read 0.13 ms median
                // beside 1UBQ's 3.13 because it was rastered, and the only
                // sign of that was a line that did not appear.
                print("tier C    NOT TRACED — \(why), so the figure is "
                      + "rastered. The gpu figure above is a rastered "
                      + "frame and does not compare with a traced one.")
            } else {
                // The honest third case: not traced, and nothing said why.
                // **WITH THE TWO FACTS THAT NARROW IT**, because "nothing
                // recorded a reason" sent its first reader to the wrong
                // half of the condition. Tracing happens only when the
                // script ASKS and the tier allows, and `prepareTracer` —
                // which owns every refusal message — is not even called
                // unless both hold. So the report says which.
                let samples = FrameCounter.shared.settledSamples
                let asked: String
                if FrameCounter.shared.askedForShadows {
                    asked = "the script DID ask for shadows and no reason "
                        + "was recorded — a refusal is going unsaid"
                } else {
                    asked = "the script did not ask for shadows, so "
                        + "nothing was refused; this gpu figure is a "
                        + "rastered frame and does not compare with a "
                        + "traced one"
                }
                print("tier C    0 of \(n) frames traced: " + asked
                      + " (\(samples) settled samples)")
            }
            // **DID THE CAMERA ACTUALLY TURN?** A spinning figure and a
            // still one both render frames at 60 fps, so the frame count
            // cannot tell them apart — and a verb that reports success while
            // the picture sits still is the defect this whole audit is about.
            let turned = FrameCounter.shared.degreesTurned
            if turned > 0 {
                print(String(format: "spin      %.0f° turned over %.1fs",
                             turned, seconds))
            }
            // **WERE THE OTHER STRUCTURES ACTUALLY DRAWN?** The atom count
            // above is the CURRENT member's, so a composited figure and a
            // single-structure one report the same number — and a verb that
            // claims to superpose while drawing one molecule is the defect
            // this whole audit is about.
            let peers = FrameCounter.shared.composedPeers
            if peers > 0 {
                let aligned = FrameCounter.shared.composedAligned
                print("compose   \(peers) peer structure(s) drawn with "
                      + "\(FrameCounter.shared.composedAtoms) atoms between "
                      + "them, \(aligned) carrying an alignment transform")
            }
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
    @ObservedObject private var requests = FileRequests.shared
    @Environment(\.colorScheme) private var colorScheme

    private var theme: Theme {
        // §7.2: two palettes built independently, selected — never inverted.
        // The user's choice wins; `nil` follows macOS, which is the default
        // and the only behaviour this had before.
        Theme.of(preference: requests.appearance,
                 system: colorScheme == .dark ? .dark : .light)
    }

    var body: some View {
        // **WHAT THE SESSION HOLDS, for the harness only.**
        //
        // `--resettest` posts a real click on the `reset` link and has to
        // be able to ask whether the session emptied. It cannot read
        // SwiftUI state, and a screenshot of the splash would say the
        // doors are back without saying the script behind them is gone —
        // which is exactly the half-done reset the link must not be.
        //
        // Written here rather than in `resetSession` and at every load:
        // one place that re-reads the state whenever the view rebuilds
        // cannot drift from it, and two places that write it on their own
        // events can. This project's commonest defect is the second
        // shape.
        //
        // **AND IT IS A CALL WITH A `return` AFTER IT**, not three
        // statements in the builder. Written inline, the three assignments
        // turned `body` into a multi-statement `ViewBuilder` closure and
        // the compiler gave up on it: *"unable to type-check this
        // expression in reasonable time"*, 200 lines further down. One
        // call and an explicit `return` leaves the view a single
        // expression, which is what it was. The same thing happened on
        // 2026-12-07 adding a closure to `CentreProbe`.
        noteSessionForHarness()
        return // **ONE TOOLBAR, NOT A RAIL AND A TAB ROW.**
        //
        // Fable's third finding: a 60 pt column down the left held seven
        // icons, and a separate row above held two words, so the window
        // spent a full column and a full row on about nine controls and
        // the figure started 60 pt from the left edge. The tools and the
        // workspace tabs are both "which mode am I in", so they are one
        // row, and the viewport reaches the window.
        VStack(spacing: 0) {
            // **THE ROW OF TABS AND ICONS IS GONE, 2026-11-26.**
            //
            // Marc: *"Remove the top menu and icons; let's do this to double
            // down on making GAWP fully language-driven."* It held the four
            // workspace tabs and seven tool icons, and every one of them was
            // a second way to say something the language already says —
            // `show the protein as cartoon` is what the cartoon icon wrote,
            // through `Shell.Tool.statement`, into the same command layer a
            // typed line goes through.
            //
            // **NOTHING IT REACHED WAS ORPHANED**, which is the part that
            // took the work. §2's standing rule is that "⌘K is never the
            // only route to a feature", and with the rail gone the MENU BAR
            // is what keeps that true: the workspaces moved to a Workspace
            // menu on ⌘1–⌘4, and the three pointer MODES — pointer, lasso,
            // measure — to a Tool menu, because a mode is the one thing on
            // that row the language genuinely could not say. The other four
            // icons needed nothing: they were sentences already.
            //
            // The viewport now starts at the top of the window, which is
            // also what `focusMode` used to be for.
            VStack(spacing: 0) {
                // **THE CONTEXT BAR** — interface concept C, chosen
                // 2026-11-22. One row that changes with the selection and
                // the active tool, rather than the five floating overlays
                // that used to fight for the viewport's corners.
                //
                // It also takes over the structure badge, which was an
                // overlay in the top trailing corner with nothing arbitrating
                // space between it and the labels drawn wherever residues
                // happened to project.
                // **THE BAR ACROSS THE TOP IS GONE.** Marc, 2026-11-25.
                //
                // It was a 40 pt strip naming the structure, its method and
                // its extent, there whether or not anyone needed it. Those
                // facts now sit on the one line above the command bar, and
                // only when nothing is selected — so they are where the
                // reader already is instead of as far from it as the window
                // allows, and the viewport keeps the 40 pt permanently.
                //
                // `ContextBar.provenance` stays, because it assembles the
                // sentence this line shows, and it is in `GAWPStyle`
                // because arithmetic a reader will believe needs a test.
                //
                // `ContextBar.model` DID NOT, though this comment said it
                // did for four builds. It built the deleted bar's `Model`
                // and was called by nothing but its own tests; it and
                // `ContextBarView` went on 2026-11-26, found by the release
                // build's warning about a binding inside it that the two
                // moved menus used to read.
                ZStack(alignment: .topLeading) {
                    swiftUIColour(theme.viewportGround).ignoresSafeArea()
                    switch workspace {
                    case .canvas:
                        canvasView
                    case .script:
                        ScriptWorkspaceView(workspace: $script, theme: theme,
                                            onChange: rebuildFromScript)
                    case .sheet:
                        SheetWorkspace(measurements: measurements,
                                       theme: theme)
                    case .timeline:
                        TimelineWorkspace(
                            frames: contents.frameCount,
                            current: $currentModel, theme: theme,
                            onStatement: submit)
                        // v1.1 per §8. Reachable only when the session has the
                        // data for them, so this is not a dead end a user can
                        // wander into.
                        Placeholder(workspace: workspace, theme: theme)
                    }

                    // **THE SELECTION POPOVER IS GONE.** Marc,
                    // 2026-11-25, on Fable's recommendation — which
                    // reverses Fable's own of five days earlier.
                    //
                    // It put the verb about 20 pt from its object, which
                    // was a real improvement on the far-right dropdowns it
                    // replaced. Two things made it the wrong answer in the
                    // end: the right-click menu already carries the same
                    // four verbs from the same `MenuCatalogue`, with the
                    // subject in every title, at 0 pt; and a capsule
                    // anchored to a centroid DRIFTS ACROSS THE MOLECULE as
                    // the camera turns, covering the thing it names.
                    //
                    // The verbs are on the one line now. The property that
                    // mattered survives — a verb is never drawn beside a
                    // noun it would not act on — and it is now an invariant
                    // a test holds over every combination of live contexts
                    // rather than a consequence of where a view was put.
                }
                // THE STATUS OVERLAY, over the figure rather than beside it.
                //
                // TOP-LEADING, and the corner matters. The first version put
                // it bottom-leading, where it landed on top of the LEGEND —
                // the precise complaint that started this work. The legend
                // and the scale bar are figure CONTENT: they appear in the
                // exported figure and own the bottom corners. The
                // Ramachandran plot holds the top-trailing one. Top-leading
                // is the corner the structure badge vacated, and chrome
                // belongs there.
                // **THE STATUS OVERLAY IS GONE**, Marc 2026-11-25.
                //
                // It carried three things in the top-left corner: result
                // and problem cards, the pre-run echo, and the accession
                // completions. All three are now where the user is already
                // looking — the problems on the line, the echo and the
                // completions in the tray directly above the input they
                // belong to.
                //
                // Its own comment argued that status "over the viewport is
                // always visible and costs it nothing". True of the space
                // and false of the attention: a card in the far corner is
                // 1,900 pixels from the field that caused it, and the
                // completions for what you are typing were the worst of
                // them — a list of answers as far from the question as the
                // window allows.
                // **INSIDE THE PANEL, NOT BELOW IT.**
                //
                // §9 asks for the track ribbon "under the viewport" and §6
                // says the command layer never moves, and both were built as
                // SIBLINGS of the viewport in a vertical stack — so they did
                // not overlap the figure, they took space from it. Giving
                // the ribbon a constant height stopped the viewport changing
                // size; it left it permanently smaller than the panel.
                //
                // Marc, twice: the viewer panel stays the same full size and
                // every overlay goes inside it. So the panel is the whole
                // area and these float over the bottom of it, which is also
                // what makes the figure the thing the window is mostly made
                // of. `Shell.floatingBottomStrip` is the height they claim,
                // read by the legend and the scale bar so the figure's own
                // corner furniture clears them.
                // **NOT OVER THE HELP PAGE.**
                //
                // Marc, 2026-12-03: clicking `help` *"should replace the
                // splash screen"*. The page is an overlay on the canvas and
                // this strip is an overlay on the shell, so the sequence
                // panel and the command bar drew ON TOP of the
                // documentation — and because the page runs the full height
                // of the window, its scrolling text reappeared in the few
                // points below the command bar and was cut off by the
                // window edge. A verb row with the command bar through the
                // middle of it.
                //
                // The same `!requests.showingHelp` the scale bar and the
                // colour legend already carry, applied to the last two
                // things that were still drawing over it.
                .overlay(alignment: .bottom) {
                    if !requests.showingHelp { bottomStripContent }
                }
                .onPreferenceChange(BottomStripHeightKey.self) { h in
                    bottomStrip = h
                    ChromeInsets.bottom = h
                    requests.bottomStripHeight = h
                }
                }
                // **THE SCRIPT LIVES BESIDE THE FIGURE** (concept 1,
                // "Margin"). It was reachable only at `⌘2`, which is the
                // arrangement PyMOL, ChimeraX and Mol* all have and which
                // Marc asked to beat: a place you GO rather than something
                // you read while you work.
                //
                // An OVERLAY rather than an `HStack` beside the viewport.
                // Wrapping the ZStack in an HStack collapsed the whole shell
                // to the top half of the window -- a `ScrollView` has no
                // intrinsic height, so the row sized to its content -- and
                // two attempts to constrain it changed nothing. An overlay
                // does not participate in the sizing it would otherwise
                // break, and §7.1 asks for "translucent inspectors that
                // sample what sits behind them" in any case, so the column
                // reading over the figure is the intended look rather than a
                // concession.
                //
                // Only beside the canvas: `⌘2` IS the script, and two copies
                // of it on one screen is the duplication §2 already removed
                // from the structure badge.
                // **`safeAreaInset`, NOT `.overlay`.** An overlay does not
                // participate in layout, so the sequence, secondary and
                // observed tracks — and the command bar — ran UNDERNEATH the
                // column. Marc: "the sequence, secondary and observed run
                // under the glass margin". `safeAreaInset` places the view
                // AND insets everything behind it by the same width, which
                // is what a docked column needs and what an overlay can
                // never give. It also avoids the `HStack` that collapsed the
                // whole shell to the top half of the window.
                .safeAreaInset(edge: .trailing, spacing: 0) {
                    // **AND IT OBEYS ⌥⌘I AND FOCUS MODE.** A
                    // `safeAreaInset` that is conditionally absent gives
                    // the width back to the viewport, which is the whole
                    // point of being able to hide it; an overlay would
                    // only have stopped drawing.
                    if workspace == .canvas, scriptVisible {
                        marginColumn
                            // **UP TO THE TOP OF THE CANVAS, which it did
                            // not reach.** Marc, 2026-12-02: *"increase
                            // height of right margin panel to fill to the
                            // top of the canvas (with consistent padding
                            // same as bottom)"*.
                            //
                            // The window is `.hiddenTitleBar`, so the
                            // FIGURE runs under the traffic lights — the
                            // canvas takes `.ignoresSafeArea(edges: .all)`
                            // a few hundred lines below. The column did
                            // not, so it began at the bottom of the title
                            // bar's safe area: measured on 1UBQ at 84
                            // drawable pixels, 42 pt, against the 8 pt it
                            // keeps at the bottom. The panel's own
                            // `.padding(.top, Chrome.tight)` was being
                            // added to an inset nobody had asked for.
                            //
                            // Only the TOP edge. The trailing edge is what
                            // `safeAreaInset` is insetting the viewport by,
                            // and the bottom is already where it should be.
                            .ignoresSafeArea(.container, edges: .top)
                            .background(GeometryReader { geo in
                                Color.clear
                                    .onAppear {
                                        ChromeInsets.trailing = geo.size.width
                                        requests.marginWidth = geo.size.width
                                    }
                                    .onDisappear {
                                        ChromeInsets.trailing = 0
                                        requests.marginWidth = 0
                                    }
                                    .onChange(of: geo.size.width) { _, w in
                                        ChromeInsets.trailing = w
                                        requests.marginWidth = w
                                    }
                            })
                    }
                }
        }
        // **THE SWITCH USED TO FLOAT HERE**, at the window's top-trailing
        // corner, and on 2026-12-10 it moved into the margin column —
        // Marc: *"Place the light/dark switcher at the top (with
        // padding)"*. See `MarginView.body`.
        //
        // It is worth saying what it cost where it was, because the cost
        // was invisible: a floating control reserves space in every view it
        // floats over, and nothing connects those reserves to it. This one
        // held seven grid units of blank at the top of the margin and nine
        // at the top of the canvas, in two files, each with a comment
        // explaining the number and neither naming the other. Both are
        // gone, and the space they held is the space Marc asked for.
        .background(swiftUIColour(theme.chromeGround))
        // **A MENU ITEM'S SENTENCE, THROUGH THE COMMAND BAR'S OWN PATH.**
        // Here rather than in `CanvasWorkspace` because `submit` lives on
        // this view — the same function the command bar calls on Return.
        .onChange(of: requests.statementRequested) { _, line in
            guard let line, !line.isEmpty else { return }
            requests.statementRequested = nil
            // **THE MENU BAR SAID `the protein` TO A DNA DUPLEX.**
            //
            // 24 items in `MenuCatalogue` name `the protein`, and on
            // 1BNA — a B-DNA dodecamer with no protein in it — every one
            // of them reported *"`the protein` selects no atoms, so
            // `show the protein as cartoon` left the figure as it was"*
            // and changed nothing. Clicking Show ▸ Protein as Cartoon on
            // a nucleic-acid entry did nothing at all.
            //
            // `LoadDefaults.polymerSubject` has answered this since the
            // load defaults got it wrong once already, and the tool rail
            // asks it through `subjectForTools`. The menu bar never did.
            // Built, and wired to one caller of three.
            //
            // Substituted HERE because `items(_:)` is static and has no
            // structure to ask, and because this is the single point
            // every menu sentence passes through. The catalogue keeps
            // the canonical wording, so `MenuCatalogueTests` still
            // checks the sentence it checks today, and on a protein the
            // substitution is a no-op.
            submit(line.replacingOccurrences(of: "the protein",
                                             with: subjectForTools))
        }
        // **A RECIPE IS TYPED, ONE LINE AT A TIME.** Each goes through
        // the same `submit` a menu item or a keystroke uses, in order,
        // so the margin shows four statements and not one opaque
        // "applied recipe" — §1's rule that the click is a way of
        // typing, kept rather than excepted for the convenient case.
        .onAppear {
            // After the view exists, so `utterance` and `submit` are live.
            if let n = FileRequests.launchIndex("--recipe"),
               n >= 0, n < MenuCatalogue.recipeTree.count,
               case let .recipe(_, lines) = MenuCatalogue.recipeTree[n] {
                FileRequests.shared.recipeRequested = lines
            }
            if let n = FileRequests.launchIndex("--fillin") {
                let all = MenuCatalogue.treeTemplates
                if n >= 0, n < all.count {
                    FileRequests.shared.draftRequested = all[n]
                }
            }
        }
        .onChange(of: requests.recipeRequested) { _, lines in
            guard let lines, !lines.isEmpty else { return }
            requests.recipeRequested = nil
            for line in lines {
                submit(line.replacingOccurrences(of: "the protein",
                                                 with: subjectForTools))
            }
        }
        // **A FILL-IN IS NOT SUBMITTED.** It is put in the bar with the
        // blank still in it, and the user finishes the line. Submitting
        // it would send `select residues with B-factor above ____` to
        // the parser, which would rightly refuse.
        .onChange(of: requests.draftRequested) { _, draft in
            guard let draft, !draft.isEmpty else { return }
            requests.draftRequested = nil
            utterance = draft.replacingOccurrences(of: "the protein",
                                                   with: subjectForTools)
            commandFocused = true
            // **SAID OUT LOUD, because a fill-in writes no statement.**
            // Every other menu item can be checked by reading the
            // script; this one deliberately does not reach it, so
            // without a line here the only way to see it work is to
            // look at the command bar — and the menu bar that fires it
            // cannot be clicked by a script. Same shape as the `menu`
            // line above, for the same harness.
            // **STDERR, NOT `print`.** stdout is block-buffered into a
            // redirected file and the harness ends these runs with
            // `kill -9`, which discards the buffer — so a `print` here
            // appeared only when some other output happened to overflow
            // 4 KB first. That is a diagnostic that reports whether the
            // run was chatty, not whether the draft landed.
            FileHandle.standardError.write(
                Data("draft     \(utterance)\n".utf8))
        }
        // **THE RULER'S COLOUR BUTTONS PUT THE FIGURE IN THE SAME
        // SCHEME.**
        //
        // Marc, 2026-12-03: *"clicking the 'chemistry' and 'Figure color'
        // buttons on the ruler should update the structure colour to
        // match"*. They changed the ruler alone, so two rows of colour
        // under the figure described a scheme the figure was not using.
        //
        // An observer rather than the picker's setter, because
        // `--seqcolour` assigns the state directly: a submit in the
        // setter would work for a click and not for the flag, and the
        // harness would then photograph a ruler and a figure in
        // different schemes and call it correct.
        //
        // Through `submit`, so it is a script line — §1 makes the script
        // the state, and a colour that vanished on reload would be
        // chrome pretending to be a figure. `.figure` writes nothing: it
        // means "mirror what the script already says".
        // **WHEN THE MOTIFS ARRIVE, THE FIGURE TAKES THEM.**
        //
        // Marc, 2026-12-03: a kinase should LOAD coloured by its KLIFS
        // motifs, a GPCR by its GPCRdb segments. The lookup takes a
        // second or two, so this cannot happen at load: it happens when
        // the answer lands, which is why it is an observer.
        //
        // The map goes onto the `Structure` rather than into the
        // renderer's hands, because the renderer already takes a
        // structure and a property name — the same road `by chain` and
        // `by secondary structure` travel — and a second channel would
        // be a second way for the panel and the figure to disagree.
        //
        // The statement is submitted, so it is a script line like
        // everything else: it survives a save, undo reaches it, and a
        // reader can see why the figure is coloured as it is. It is NOT
        // submitted if the user has already coloured the protein
        // themselves, because overwriting a deliberate choice with a
        // default is worse than not having the default.
        .onChange(of: motifSource) { _, _ in adoptMotifs() }

        .onChange(of: requests.sequenceColouring) { _, mode in
            guard structure != nil,
                  let line = mode.structureStatement else { return }
            // **THE SCRIPT ALREADY SAYS IT, SO DO NOT SAY IT TWICE.**
            //
            // Right on its own terms — a second identical `colour the
            // protein by secondary structure` is a line that changes
            // nothing and a card a reader has to look at twice. It is
            // also what keeps `mirrorRulerToScript` from feeding this
            // handler: that one moves the row to the scheme the script
            // is in, and this one would answer by writing the sentence
            // the row was moved to match.
            guard scriptColourMode != mode else { return }
            submit(line)
        }
        .onChange(of: requests.workspaceRequested) { _, w in
            guard let w else { return }
            requests.workspaceRequested = nil
            // **STILL PROGRESSIVE.** The tabs appeared only when their data
            // existed — `INTERFACE.md`'s decision of 2026-11-17 — and a
            // menu cannot hide its own items, because `CommandMenu` is
            // static and cannot read this view's state. So the rule moves
            // to the moment of asking: the workspace opens when it has
            // something in it, and says why when it has not. A menu item
            // that silently does nothing would be worse than either.
            guard Shell.availableWorkspaces(contents).contains(w) else {
                note("There is no \(w.title.lowercased()) yet.")
                return
            }
            workspace = w
        }
        .onChange(of: requests.toolRequested) { _, tool in
            guard let tool else { return }
            requests.toolRequested = nil
            useTool(tool)
        }
        .onAppear { onShellAppear() }
        // AND WHILE THE APP IS ALREADY RUNNING: ⌘O, a second file
        // double-clicked, a drop. `onAppear` fires once and would leave every
        // later request ignored, which looks exactly like the menu item doing
        // nothing.
        // **THE THREE CHROME TOGGLES ARRIVE AS COUNTER BUMPS.** A static
        // `CommandMenu` cannot hold a binding to this view's state, so the
        // menu says "asked again" and the shell flips its own.
        .onChange(of: requests.undo) { _, _ in undoLastStatement() }
        .onChange(of: requests.redo) { _, _ in redoLastStatement() }
        .onChange(of: requests.recoverRequested) { _, _ in recoverSession() }
        .onChange(of: requests.toggleScript) { _, _ in
            // Asking for the script while in Focus mode means leaving it —
            // otherwise the item appears to do nothing, which is how a
            // user concludes a feature is broken.
            if focusMode { leaveFocusMode() }
            showScript.toggle()
        }
        .onChange(of: requests.toggleSequence) { _, _ in
            if focusMode { leaveFocusMode() }
            showSequence.toggle()
        }
        .onChange(of: requests.toggleFocus) { _, _ in
            if focusMode {
                leaveFocusMode()
            } else {
                // **REMEMBER WHAT THEY HAD.** Leaving Focus mode must put
                // the window back as the reader left it, not at a default
                // they never chose — someone who had hidden the script
                // before pressing ⇧⌘F should not find it back afterwards.
                focusRestoreScript = showScript
                focusRestoreSequence = showSequence
                focusMode = true
            }
        }
        // **⌘E OUTSIDE THE CANVAS SAYS SO, AND RELEASES THE FLAG.**
        //
        // `exportRequested` is a Bool and the ONLY thing that clears it is
        // `performExport`, which lives on `CanvasWorkspace`. In the Script,
        // Sheet or Timeline workspace that view is not in the tree, so the
        // flag stuck at `true` — and every later ⌘E was a true-to-true
        // write that `onChange` does not fire on. One ⌘E in the Script
        // workspace broke export for the rest of the session, silently.
        // Found in fable's end-to-end review, 2026-11-29.
        //
        // This handler is on `ShellView`, which is always present, so it is
        // the one place that can answer when the canvas cannot.
        .onChange(of: requests.exportRequested) { _, wanted in
            guard wanted, workspace != .canvas else { return }
            requests.exportRequested = false
            note("⌘E exports the figure, and the figure is in the Canvas. "
                 + "Switch to it (⌘1) and export from there.")
        }
        // **A SPAN THE USER CHOSE IS NOT REFITTED AWAY.** Without this
        // flag, making the window wider would undo the zoom the user had
        // just asked for — trading one silent override for another.
        // `fitChain` clears it: "fit" is a request to go back to what the
        // panel decides, which is what a refit then does.
        .onChange(of: requests.zoomIn) { _, _ in
            seqWindow = seqWindow?.zoomed(by: 0.6)
            seqWindowZoomed = true
        }
        .onChange(of: requests.zoomOut) { _, _ in
            seqWindow = seqWindow?.zoomed(by: 1.0 / 0.6)
            seqWindowZoomed = true
        }
        .onChange(of: requests.fitChain) { _, _ in
            seqWindow = seqWindow?.fitted()
            seqWindowZoomed = false
        }
        .onChange(of: requests.focusSearch) { _, _ in
            // The panel has to be on screen for its search field to take
            // focus, so asking to search is also asking to see it.
            if focusMode { leaveFocusMode() }
            showSequence = true
            searchFocused = true
        }
        .onChange(of: requests.toOpen) { _, url in
            if let url { open(url) }
        }
        // **THE GLASS MUST BE IN THE SAME SCHEME AS THE TEXT.**
        //
        // This was `nil` — follow the system — while `theme` is GAWP's own
        // choice, which defaults to dark. On a Mac set to Light that put
        // 95% grey text on light-scheme Liquid Glass, and the placeholders,
        // menus and segmented pickers followed macOS too. Most of "the
        // text cannot be read" was this, not the scrim: fable found it by
        // reading `FileRequests.appearance` against this line.
        //
        // §7.2's rule is unaffected — the two palettes are still built
        // independently and selected, never inverted. This only tells
        // AppKit which of them the window is in.
        .preferredColorScheme(theme.appearance == .dark ? .dark : .light)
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
    /// The ribbon columns the script's current selection covers.
    ///
    /// The 3D → ribbon half of §9's bidirectional link. The ribbon has written
    /// `select` lines since Phase 4 and **nothing read them back**, so a click
    /// in the viewport left the ribbon blank and the two halves of the
    /// interface disagreed about what was selected.
    ///
    /// A span rather than a set, because the ribbon draws one band: a
    /// scattered selection is reported as the range it spans, which is honest
    /// about the extent and makes no claim about what is inside it. The halo
    /// in the 3D view remains exact.
    private var selectedSpan: Set<Int> {
        // **`selected`, NOT `lastSelection` — THE THIRD READER TO GET THIS
        // WRONG.**
        //
        // `lastSelection` is the antecedent a pronoun refers back to, and
        // every show, colour and hide sets it. The atom halo read it once
        // and lit the whole protein after `show the protein as cartoon`;
        // that was fixed, the cartoon's rim was fixed, and the RIBBON was
        // left reading it. So the sequence panel highlighted the whole chain
        // after any styling statement, and a real `select` could not be told
        // apart from it — half of Marc's "selections still not working",
        // in the direction that runs from the structure to the panel.
        //
        // The guard that was supposed to prevent this searched for one
        // spelling, `guard let key = sceneState.lastSelection`, and this
        // site says `scene.scene.lastSelection`. It now looks for the name.
        guard let s = structure, let key = scene.scene.selected,
              let sel = CanvasWorkspace.resolveKey(key, scene.scene, s)
        else { return [] }
        var residues: Set<Int> = []
        for i in 0..<s.atomCount where sel.contains(i) {
            let r = Int(s.atoms.residueIndex[i])
            if r >= 0 { residues.insert(r) }
        }
        // THROUGH THE RIBBON'S OWN COLUMNS, not by assuming a column index
        // IS a residue index. It is not: columns run along one chain and skip
        // nothing, while residue indices run across the whole structure and
        // include every water. Treating them as the same number draws the
        // band in the wrong place — further wrong the more chains and solvent
        // a file carries, and perfectly right on a single-chain fixture with
        // no waters, which is exactly the shape of bug that survives testing.
        // **THE COLUMNS THEMSELVES, NOT THEIR RANGE.**
        //
        // This used to return `RibbonSpan(from: min, to: max)`, which is a
        // CONTIGUOUS band. A disulphide is residues 3 and 40, so selecting
        // one drew a bar across all thirty-eight residues between them,
        // thirty-six of which are not selected. The same goes for a ligand
        // site, a catalytic set, or anything else picked in 3D that is not
        // one run — which is most of what a person selects.
        //
        // It stayed invisible because every fixture a test selected on
        // used a contiguous range, where min…max and the set agree
        // exactly. The derived annotations are what made it fire on every
        // click.
        guard let ribbon else { return [] }
        var out: Set<Int> = []
        for c in ribbon.columns {
            guard let r = c.residueIndex, residues.contains(r) else { continue }
            out.insert(c.column)
        }
        return out
    }

    private func handleRibbon(_ gesture: RibbonGesture) {
        // **THE HOVER WAS BEING THROWN AWAY.** The ribbon has emitted
        // `.hover(span)` since the track rows were built, and this guard
        // discarded it on the first line — `RibbonGesture.mutatesState`
        // exists precisely to distinguish the two, and the only consumer
        // used it to ignore one of them.
        //
        // It is Marc's pointer level now: pointing at a residue names it,
        // and pointing at one that carries a site names the site instead,
        // because `disulphide 6–127` is more use than `CYS 6`.
        if case .hover(let span) = gesture {
            guard let ribbon, span.from >= 0,
                  span.from < ribbon.columns.count else {
                pointed = nil
                InteractionTest.pointedLabel = nil
                return
            }
            let p = ribbon.columns[span.from].pointed(inChain: ribbonChain)
            pointed = .init(label: p.label, evidence: p.evidence)
            InteractionTest.pointedLabel = p.label
            return
        }
        guard gesture.mutatesState else { return }
        // **A SITE MARKER SELECTS WHAT IT STANDS FOR — ON THE SITES ROW.**
        //
        // A click on one cysteine of a disulphide selects both; on one
        // contact residue of a ligand site, the site. The annotation is the
        // pair, and selecting half of it answers a different question from
        // the one the click asked. Only for a single-column click: a DRAG
        // is a deliberate range and must not be widened.
        //
        // **AND ONLY WHERE THE MARKER IS.** This used to apply to every
        // row, because the gesture did not say which row it came from. So
        // clicking residue 50 in the RULER, or its letter in the sequence,
        // selected the disulphide partner 81 as well — which is exactly
        // what "off register" looks like from outside, and survived the
        // repair of the geometry that first caused it. A reader pointing at
        // the sequence is pointing at a residue; a reader pointing at the
        // sites row is pointing at an annotation.
        if case .click(let c, .sites) = gesture, let ribbon,
           let site = ribbon.siteStatement(atColumn: c),
           let parsed = try? Canon.parse(site) {
            _ = scene.apply(parsed)
            _ = script.append(parsed)
            // **A SECOND PATH THAT WRITES A LINE.** The command bar goes
            // through `submit`; the ribbon applies and appends here. The
            // harness has to see both or it reports that a click wrote
            // nothing when it wrote the wrong thing.
            InteractionTest.statements.append(parsed.render())
            contents.scriptStatementCount = scene.scene.statementCount
            // The annotation's own evidence, under the line the click
            // wrote. Without it the margin says a selection happened and
            // not why those residues.
            if let why = ribbon.columns[c].siteLabel {
                recordNotices(["site     " + why])
            }
            return
        }
        // **A CLICK ON THE RULER OPENS THE RESIDUE, exactly as a click on
        // the molecule does.** Marc, 2026-11-29.
        //
        // It used to write a bare `select residue 45 of chain A`: the halo
        // lit and no atoms were drawn, while the same residue clicked on the
        // structure got `show … as sticks` and a selection of everything
        // open. Two surfaces one above the other answering the same gesture
        // two different ways, and the sequence — the one a reader is most
        // likely to click — was the one that did less.
        //
        // Through `setOpenResidues` and `submit`, which is the route the
        // viewport click takes, rather than this function's old
        // `scene.apply` + `script.append`: one funnel, so the sticks, the
        // halo, the script and the saved cards cannot be given four
        // different answers by two call sites. The decision itself is
        // `ResidueOpening`'s, shared with the canvas.
        guard let ribbon, let s = structure else { return }
        let span = gesture.span
        let phrases: [String] = (span.from...max(span.from, span.to))
            .compactMap { c -> String? in
                guard c >= 0, c < ribbon.columns.count,
                      let r = ribbon.columns[c].residueIndex else { return nil }
                return CanvasWorkspace.residuePhrase(r, in: s)
            }
        guard !phrases.isEmpty else { return }
        // A DRAG IS A RANGE AND NEVER A TOGGLE. Dragging across a span that
        // happens to contain an open residue must not close it, which is
        // what the click rule would do.
        let open = phrases.count == 1
            ? ResidueOpening.after(click: phrases[0],
                                   open: openResiduePhrases, adding: false)
            : ResidueOpening.after(drag: phrases,
                                   open: openResiduePhrases, adding: false)
        setOpenResidues(open)
        submit(ResidueOpening.selectStatement(open))
        // **AND THE VIEW GOES THERE.** Marc, 2026-12-02: *"clicking on a
        // residue should zoom and center on that residue, same for when i
        // click on the sequence in the ruler, use 'look at' specs"*.
        // See `ResidueOpening.lookStatement`.
        if let look = ResidueOpening.lookStatement(open) { submit(look) }
    }

    /// **A PANEL CHIP REACHES THE CANVAS THROUGH THE RULER'S OWN PATH.**
    ///
    /// Marc, 2026-11-29: *"all annotations and chips should be interactive
    /// with the structure on the canvas like the sequence ruler is."*
    ///
    /// Not "something like" the ruler: the same three lines the ruler runs.
    /// `ResidueOpening` decides, `setOpenResidues` writes the `show … as
    /// sticks` cards, `submit` writes the selection. So a residue opened
    /// from the annotations panel is the SAME open residue as one opened
    /// from the sequence row — clicking it on the ruler closes it, undo
    /// reaches it, and ⌘S saves it, none of which would be true of a panel
    /// that poked the scene directly.
    private func openFromPanel(_ phrases: [String]) {
        guard !phrases.isEmpty else { return }
        let open = ResidueOpening.after(chip: phrases,
                                        open: openResiduePhrases)
        setOpenResidues(open)
        submit(ResidueOpening.selectStatement(open))
        // **AND THE VIEW GOES TO THE MOTIF.** Marc, 2026-12-02: *"clicking
        // on an annotation in the annotation panel should zoom and center
        // on that motif or site"*. The chip names a SET, so the framing is
        // the set's — `look at` over all of it, which is what makes a
        // two-residue disulphide and a twenty-residue domain both land
        // filling the viewport. See `ResidueOpening.lookStatement`.
        if let look = ResidueOpening.lookStatement(open) { submit(look) }
    }

    /// **PFAM.** Keyed by the UniProt accession, in UniProt numbering.
    private func pfamChips(accession: String, mapping: SiftsMapping,
                           fetcher: Fetcher, in s: Structure,
                           chain: String) async -> [MarginPanels.Chip] {
        do {
            let data = try await fetcher.fetch(
                Connectors.pfam, endpointID: "entries", accession: accession,
                reason: "Pfam domains for \(accession)")
            let domains = try await Task.detached {
                try Pfam.parse(data)
            }.value
            // Kept, not just mined for chips: see `pfamDomains`.
            pfamDomains = domains
            // **AND PUT ON THE RESIDUES, which is what Marc's Domains
            // button colours by.**
            //
            // The ranges were fetched, parsed, turned into chips and then
            // dropped as far as the figure was concerned — this
            // repository's commonest defect, code called from one path
            // and not the others, in the one place where the data had
            // already crossed the network. `assign` does the SIFTS hop
            // once, here, where the fetch lands; nothing downstream maps
            // again.
            adoptDomains(DomainAnnotations.assign(domains, to: s,
                                                  using: mapping))
            return MarginPanels.pfamChips(domains, accession: accession,
                                          mapping: mapping, in: s,
                                          authorChain: chain)
        } catch {
            return [MarginPanels.Chip(id: "Pfam", label: "Pfam",
                                      state: .absent("(\(error))"))]
        }
    }

    /// **KLIFS.** Keyed by PDB ID, answering in AUTHOR numbering, and it
    /// takes two requests: the entry gives a `structure_ID` and the pocket
    /// is keyed by that.
    ///
    /// **A structure that is not a kinase is not a failure.** KLIFS answers
    /// with an empty list, and the chip says `(not a kinase)` rather than
    /// reporting an error for the commonest case in the PDB.
    private func klifsChips(pdb: String, fetcher: Fetcher,
                            in s: Structure) async -> [MarginPanels.Chip] {
        do {
            let list = try await fetcher.fetch(
                Connectors.klifs, endpointID: "structures", accession: pdb,
                reason: "KLIFS pocket for \(pdb.uppercased())",
                query: ["pdb-codes": pdb.lowercased()])
            // **AN EMPTY LIST IS THE ONLY THING THAT MEANS "NOT A KINASE".**
            // Anything else — a block, a timeout, a parse failure — is a
            // reason we do not know, and saying "not a kinase" about a
            // structure nobody asked about is a finding GAWP has not made.
            // Kept, not just mined for chips: see `klifsEntry`.
            defer { klifsEntry = try? Klifs.parseStructures(list).first }
            guard let entry = try Klifs.parseStructures(list).first else {
                return [MarginPanels.Chip(id: "KLIFS", label: "KLIFS",
                                          state: .absent("(not a kinase)"))]
            }
            let pocket = try Klifs.parsePocket(try await fetcher.fetch(
                Connectors.klifs, endpointID: "pocket",
                accession: String(entry.structureID),
                reason: "KLIFS pocket residues for \(pdb.uppercased())",
                query: ["structure_ID": String(entry.structureID)]))
            // **AND THE MOTIFS REACH THE FIGURE.**
            //
            // Marc, 2026-12-03: *"a kinase should be loaded and coloured
            // using KLIFS motifs by default, each motif in a different
            // colour"*. The pocket positions were parsed, turned into
            // chips and dropped -- the fourth thing in this function to
            // do that, after the UniProt entry, the Pfam domains and the
            // KLIFS record itself.
            //
            // `MotifGrouping` reduces `g.l.4` to the glycine-rich loop,
            // and the map is keyed by residue INDEX so the renderer
            // needs no second lookup and cannot disagree with the panel
            // about which residue is where.
            let grouped = MotifGrouping.map(klifs: pocket, in: s,
                                            chain: entry.chain)
            // **APPENDED, NOT ASSIGNED.** This used to write `motifMap`
            // directly, as did `gpcrdbChips` below it, so the figure was
            // coloured by whichever of the two was called last and
            // happened to answer. See `MotifPrecedence`: with a generic
            // source that answers for nearly everything, last-writer-wins
            // would quietly cost every kinase its DFG motif.
            if !grouped.isEmpty {
                motifAnswers.append(MotifPrecedence.Answer(
                    source: "KLIFS", assignment: grouped))
            }
            return MarginPanels.klifsChips(entry, pocket: pocket, in: s)
        } catch {
            return [MarginPanels.Chip(id: "KLIFS", label: "KLIFS",
                                      state: .absent("(\(error))"))]
        }
    }

    /// **GPCRdb.** Keyed by the UniProt ENTRY NAME lowercased, answering in
    /// UniProt numbering. A protein GPCRdb has never heard of answers 404,
    /// and that reads as `(not a GPCR)` rather than as a fault.
    private func gpcrdbChips(entry: UniProtEntry, accession: String,
                             mapping: SiftsMapping, fetcher: Fetcher,
                             in s: Structure,
                             chain: String) async -> [MarginPanels.Chip] {
        let name = GPCRdb.proteinName(uniprotEntryName: entry.name)
        do {
            let data = try await fetcher.fetch(
                Connectors.gpcrdb, endpointID: "residues", accession: name,
                reason: "GPCRdb numbering for \(name)")
            let parsed = try GPCRdb.parse(data)
            // **AND THE SEGMENTS REACH THE FIGURE**, the same way the
            // KLIFS motifs do: Marc asked for a GPCR to load coloured by
            // its TM helices as a kinase loads coloured by its motifs.
            let segments = MarginPanels.gpcrdbMotifs(
                parsed, accession: accession, mapping: mapping, in: s,
                authorChain: chain)
            if !segments.isEmpty {
                motifAnswers.append(MotifPrecedence.Answer(
                    source: "GPCRdb", assignment: segments))
            }
            return MarginPanels.gpcrdbChips(parsed,
                                            accession: accession,
                                            mapping: mapping, in: s,
                                            authorChain: chain)
        } catch let e as FetchError {
            // **404 MEANS NOT A GPCR. A BLOCK MEANS WE DID NOT ASK.**
            // GPCRdb answers 404 for a protein it has never heard of, which
            // is a real finding; a policy refusal is not, and reporting it
            // as one would put "not a GPCR" under a receptor.
            if case .httpStatus(let code, _) = e, code == 404 {
                return [MarginPanels.Chip(id: "GPCRdb", label: "GPCRdb",
                                          state: .absent("(not a GPCR)"))]
            }
            return [MarginPanels.Chip(id: "GPCRdb", label: "GPCRdb",
                                      state: .absent("(\(e))"))]
        } catch {
            return [MarginPanels.Chip(id: "GPCRdb", label: "GPCRdb",
                                      state: .absent("(\(error))"))]
        }
    }

    /// **THE RESIDUES A CLICK HAS OPENED, read out of the script.**
    ///
    /// §1 makes the script the state, so the open set is exactly the set of
    /// `show <residue …> as sticks` lines in it. A second copy kept beside
    /// the script would disagree the first time a line was undone or edited.
    /// `CanvasWorkspace.openedResidues` reads the same thing off the journal
    /// for the viewport's own click.
    private var openResiduePhrases: [String] {
        script.cards.compactMap { card in
            let st = card.statement
            guard card.enabled, st.verb == .show,
                  st.modifiers.contains(where: {
                      $0.kind == .asStyle && $0.canonical == "as sticks"
                  }),
                  let text = st.object?.text,
                  text.hasPrefix("residue ") else { return nil }
            return text
        }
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
    /// The rail's mode tool. `select` is what a click in the viewport
    /// already does, so it is the one in force at launch.
    @State private var toolMode: Shell.Tool = .select
    /// What the context bar says, kept here because the bar sits beside the
    /// workspace rather than inside it.
    @State private var selectionDetail: String?
    /// What the selection RESOLVED to, in a reader's words — `Residue GLU
    /// 170 of chain E`. Nil when there is nothing better to say than the
    /// script's own phrase. See `OverlayLine.Selected.resolved`.
    @State private var selectionName: String?

    /// **CHROME.** Which question the sequence row answers — see
    /// `SequenceColouring`. It changes how the panel is READ and not what
    /// the figure is, so it writes no sentence: the exported figure and the
    /// reloaded session are identical either way, which is the
    /// scene-versus-chrome test.
    // Held on `FileRequests` so the View menu can set it; see there.

    /// **WHAT THE RENDERER SAID, KEYED BY THE SCRIPT LINE IT FOLLOWED.**
    ///
    /// These were cards floating over the figure. A notice is the
    /// consequence of a statement, so it is shown under that statement in
    /// the margin instead — where it stays, rather than fading from a
    /// corner of the viewport.
    @State private var rendererNotices: [Int: [String]] = [:]

    /// Whether the reader has dismissed the problem currently on the line.
    ///
    /// Reset by the next act, which `OverlayLine.clears(_:)` defines in one
    /// place — a statement, an edit, Esc or a click, and NOT a pointer move,
    /// because reading the line is done with the pointer.
    @State private var problemDismissed = false

    /// **WHAT THE APP LAST SAID THAT WAS NOT A PROBLEM**, and nil once an
    /// act has moved past it.
    ///
    /// `note(…)` writes a card, and from 2026-11-25 to 2026-11-26 nothing
    /// drew a `.note` card: the status overlay that drew them was deleted
    /// and `ResultCard` was left composed by nothing. Forty-odd messages
    /// went into the record and onto no screen -- the fetch receipt, every
    /// import summary, every "changed nothing" explanation, and the reason
    /// behind a line that did not parse, which is the likeliest refusal a
    /// user meets. Build 1.35 (35) shipped that way.
    ///
    /// It is a RESULT on the line, not a problem: `problem(…)` is for the
    /// state where what the reader believes about the scene is wrong, and
    /// the refusals that qualify are routed there instead. The rest are
    /// answers, and §6 calls an answer a result.
    ///
    /// **AND IT CLEARS, WHICH THE MEASUREMENT RESULT DID NOT.**
    /// `OverlayLine` documents the result as holding "until the next act"
    /// and the app had no clearing at all: `measurements.last` is permanent
    /// state, so one measurement pinned the line to its number for the rest
    /// of the session and a selection made afterwards could never reach it,
    /// the result level outranking selection. `OverlayLine.clears(_:)` says
    /// what an act is; `submit` is where the app consults it.
    @State private var liveAnswer: OverlayLine.Answered?
    /// The parts of the answer `tally(of:)` computed during this run, so the
    /// answer line can show it without resolving the selection twice. See
    /// `tally(of:)`.
    @State private var lastTally: (value: String, criteria: String)?

    /// **WHERE THE CURRENT ACT STARTS IN `cards`.**
    ///
    /// `OverlayLine`'s own documentation: a problem "lasts one act, so it
    /// cannot become a banner". It became a banner. `liveProblem` scanned
    /// the WHOLE record in reverse, and `cards` is append-only, so one
    /// refusal pinned the line to `Not run · make it pretty` for the rest of
    /// the session: every selection, every hover and every structure line
    /// after it was outranked by a complaint about a statement the user had
    /// already moved on from. Only the Dismiss button cleared it.
    ///
    /// `submit` did the opposite of clearing it, and read as though it were
    /// clearing: `if OverlayLine.clears(.statement) { problemDismissed =
    /// false }` RE-ARMS a dismissed problem rather than retiring a live one.
    ///
    /// So an act records where it began, and the line considers only what
    /// this act said. Verified with `--script`, which prints the line beside
    /// the record: before, a refusal on line 4 was still on the line after
    /// line 5 applied; after, line 5's selection reaches it.
    @State private var actBegan = 0


    /// **WHAT THE POINTER IS OVER**, from any surface that tracks one.
    ///
    /// Marc chose, on 2026-11-25, that pointing beats the selection: the
    /// reverse makes hover useless whenever anything is selected, which is
    /// nearly always. It is safe because the selection keeps its halo and
    /// its band while you point, so only the line changes — and it changes
    /// back the moment the pointer leaves, which is what setting this to
    /// nil does.
    @State private var pointed: OverlayLine.Pointed?

    /// Attaches what the renderer said to the line that caused it.
    ///
    /// A method, not a closure in the body: a dictionary subscript with a
    /// default, inside a closure, inside this view's body, is where the
    /// type-checker's budget runs out — the same wall `CanvasWorkspace` hit.

    /// Everything the shell does on first appearance, lifted out of
    /// the body. ~200 lines inside a closure is ONE expression to the
    /// type-checker, and this view had reached the same wall
    /// `CanvasWorkspace` did: adding one `@State` failed the build on
    /// an untouched line 70 above.

    /// The sequence panel and the command bar, which float over the
    /// bottom of the viewport. Lifted out for the same reason as
    /// `canvasFurniture`.
    @ViewBuilder private var bottomStripContent: some View {
                // **24 PT BETWEEN THE TWO BOTTOM PANELS, AND THE NUMBER
                // IS NOT A TASTE — IT IS WHERE THE GLASS STOPS MERGING.**
                //
                // Marc, 2026-12-02: *"add padding between sequence panel
                // and bottom command panel"*. At `Chrome.tight` they read
                // as one sheet of glass with a line across it.
                //
                // The first fix was `Chrome.inner`, 12 pt, the next step on
                // the 4/8/12/16 scale — and it changed NOTHING on screen.
                // Measured in real screenshots, a column of pixels through
                // the gap: the panels moved apart in the layout (the
                // strip's top edge rose by exactly 4 pt) and the gap stayed
                // the same luma as the panels. Liquid Glass BLENDS nearby
                // glass shapes into one surface, so the system filled the
                // space with the thing the space was meant to break up.
                //
                // Measured at four widths, luma through the gap at three
                // columns: 8 pt and 12 pt and 16 pt all merge; 24 pt leaves
                // 14 drawable pixels of canvas; 32 pt leaves 30. 24 is the
                // smallest that actually separates them, and 32 spends a
                // third of a sequence track on a gap.
                //
                // So it is written as `Chrome.panel + Chrome.tight` rather
                // than as 24: two numbers from the scale, with this comment
                // saying why their sum and not the next single step.
                VStack(spacing: Chrome.panel + Chrome.tight) {
                    if let ribbon = shownRibbon, workspace == .canvas,
                       sequenceVisible {
                        RibbonView(ribbon: ribbon, theme: theme,
                                   colouring: requests.sequenceColouring,
                                   figureColours: figureResidueColours,
                                   figureScale: ribbonScale,
                                   onGesture: handleRibbon,
                                   selected: selectedSpan,
                                   outlined: Set(searchResult?.columns ?? []),
                                   window: seqWindow,
                                   header: GAWPApp.isRenderingSnapshot
                                           ? nil
                                           : AnyView(sequenceColouringToggle),
                                   onScrub: { f in
                                       seqWindow = seqWindow?.centred(
                                           on: seqWindow?.column(
                                               atFraction: f) ?? 0)
                                   })
                            // **THE PANEL IS TALLER FOR THE WHOLE-CHAIN
                            // ROW.** It was pinned at 10 grid units, which
                            // six rows and a label column already filled —
                            // so the new row's `frame(height:)` was
                            // honoured in the layout and squeezed in the
                            // draw, and its residue numbers were clipped
                            // off the bottom of a band 14 pt tall instead
                            // of 32. Measured by rendering it and looking,
                            // which is the only thing that shows a row
                            // being compressed rather than absent.
                            // ONLY WHEN THERE IS A WHOLE-CHAIN ROW. A
                            // chain that fits has none, and taking 32 pt
                            // of viewport for a row that is not drawn is
                            // the kind of furniture §2 refuses.
                            // **AND THE HEADER'S OWN HEIGHT, WHEN IT IS
                            // DRAWN.** A fixed height with a new row inside
                            // it is exactly how the whole-chain row came to
                            // be honoured in the layout and squeezed in the
                            // draw. Nothing is added in a snapshot, where
                            // the header is `nil`, or the stored figure
                            // carries a band of empty glass.
                            .frame(height: CGFloat(IconMetrics.gridUnit)
                                   * (seqWindow.map { !$0.isWholeChain }
                                      == true ? 14 : 10)
                                   + (GAWPApp.isRenderingSnapshot
                                      ? 0 : RibbonView.headerHeight))
                            // **THE WINDOW IS ESTABLISHED FROM A REAL
                            // WIDTH**, not guessed: how many residues read
                            // at a readable size is a question about the
                            // panel on this screen, and a chain that fits
                            // is never windowed at all.
                            //
                            // Rebuilt when the chain changes, so opening a
                            // second structure does not inherit the
                            // first's window, and centred on the selection
                            // when there is one — opening a long chain in
                            // the middle of nowhere is worse than opening
                            // it at the user's own site.
                            .background(GeometryReader { g in
                                Color.clear
                                    .onAppear { fitWindow(ribbon, g.size.width) }
                                    .onChange(of: ribbon.columns.count) { _, _ in
                                        fitWindow(ribbon, g.size.width)
                                    }
                                    // **A WIDER PANEL SHOWS MORE
                                    // SEQUENCE.** This refitted only when
                                    // there was no window at all, so the
                                    // span was whatever the first
                                    // measurement happened to give and no
                                    // resize ever changed it. See
                                    // `SequenceWindow.refitted(to:)`.
                                    .onChange(of: g.size.width) { _, x in
                                        if seqWindow == nil {
                                            fitWindow(ribbon, x)
                                        } else {
                                            refitWindow(x)
                                        }
                                    }
                            })
                        // **THE COLOURING TOGGLE IS IN THE PANEL'S HEADER
                        // NOW**, passed to `RibbonView` above rather than
                        // stacked under it. It was here, in a
                        // `VStack(spacing: 0)` wrapped round the panel and
                        // clipped to `Chrome.panelRadius` — the wrapper and
                        // the clip existed only to make a control outside
                        // the glass look as though it were inside it. One
                        // surface needs neither.
                        //
                        // **THE FIND BOX IS NOT HERE EITHER.** Marc,
                        // 2026-11-25: *"move the find box to the left of
                        // the 'ask…' panel and make it the same style as
                        // the ask box"*. It sat under the tracks, which
                        // made the panel two things — a reading surface
                        // and an input — and put the only other text
                        // field in the window as far from the command bar
                        // as the panel is tall. Both fields are inputs;
                        // they belong on the same row.
                        //
                        // **AND NO OPAQUE FILL UNDER THE GLASS.** The
                        // wrapper painted `chromeGround` at 0.92 beneath a
                        // panel whose own `.glassSurface` then sampled it,
                        // so the ruler was effectively opaque and the
                        // structure never showed through.
                        // `GlassSurfaceTests.thePanelIsGlass` could not see
                        // it: it searches inside `RibbonView`, and that was
                        // in `ShellView`. The panel carries its own scrim,
                        // inside the glass where it belongs.
                    }
                    // **THE COMMAND CAPSULE** — Fable step 5. It was a
                    // full-width strip across the bottom of the window,
                    // which put the input as far from the molecule as the
                    // window allowed and spent the whole width on a line
                    // of text that is rarely more than a few words.
                    //
                    // Bottom-centre, 480 to 720 pt, so it sits under the
                    // figure and grows only as far as a sentence needs.
                    // Glass, which is the one place Fable asks for it:
                    // "GlassEffectContainer with .glassEffect for the
                    // command capsule and selection popover only".
                    // **ONE SHAPE, THREE JOBS.** The readout, then find,
                    // then ask — Fable's design and Marc's ruling of
                    // 2026-11-25. Find and ask each had their own glass a
                    // few hours ago, which was already two rims where one
                    // would do; adding the line as a third would have been
                    // the fifteenth panel rather than the answer.
                    VStack(spacing: 0) {
                        // **THE TRAY**, §6's "expands upward": the echo
                        // before anything runs, and the completions while
                        // you type. One at a time, with the echo winning —
                        // a pending statement is a question already asked,
                        // and completions are a question still being typed.
                        if let pending, !focusMode {
                            EchoView(echo: pending, theme: theme, onRun: run)
                                .padding(CGFloat(IconMetrics.gridUnit))
                            Divider().opacity(0.4)
                        } else if !completions.isEmpty, !focusMode {
                            CompletionList(completions: completions,
                                           theme: theme, onAccept: accept)
                            Divider().opacity(0.4)
                        }
                        if let line = overlayLine, !focusMode {
                            OverlayLineView(
                                line: line, theme: theme,
                                onStatement: submit,
                                onDismiss: {
                                    // One control, two meanings, decided by
                                    // what the line is showing: a problem is
                                    // dismissed and an armed tool is
                                    // cancelled. Both are chrome, so neither
                                    // writes a sentence.
                                    if line.isProblem {
                                        problemDismissed = true
                                    } else {
                                        toolMode = .select
                                        pendingMeasurement = nil
                                    }
                                },
                                sites: marginAnnotations)
                            Divider().opacity(0.4)
                        }
                        HStack(alignment: .center,
                               spacing: CGFloat(IconMetrics.gridUnit)) {
                            // **TWO BOXES THAT LOOK LIKE TWO BOXES.**
                            //
                            // Marc, 2026-11-26: *"in the bottom glass
                            // panel, make the two entry boxes
                            // distinguishable from each other, use the same
                            // fonts and styles so they are consistent"*.
                            // They were a labelled field and an unlabelled
                            // one with a hairline divider between them, in
                            // two different fonts, inside one capsule —
                            // which reads as one input with some furniture
                            // in it rather than as two places to type.
                            //
                            // Each has its own rounded well now, drawn by
                            // `entryWell`, and the divider is gone: a
                            // boundary that is already a shape does not
                            // need a line as well.
                            // Wide enough for its own prompt: at 240 pt
                            // the prompt `find residue number, name or
                            // motif` was cut off mid-word, which is a worse
                            // way to say what a field takes than not saying
                            // it at all.
                            searchField
                                .frame(width:
                                        CGFloat(Shell.capsuleMinWidth) * 0.6)
                            CommandBar(utterance: $utterance,
                                       workspace: workspace, theme: theme,
                                       focused: $commandFocused,
                                       onCompile: submitLine)
                        }
                        // **ONE INSET FOR BOTH WELLS, APPLIED HERE.**
                        //
                        // The find well had no outer padding and the ask
                        // well carried its own 8, so inside a single capsule
                        // one field sat flush against the rim and the other
                        // did not — fable measured five different left text
                        // edges in this capsule. The gap between them and
                        // the gap to the rim are now the same number, which
                        // is what makes two boxes read as a pair.
                        .padding(Chrome.tight)
                    }
                    // **NO MINIMUM, BECAUSE IT WAS WIDER THAN THE WINDOW
                    // GIVES.**
                    //
                    // This read `minWidth: capsuleMinWidth * 1.5`, which is
                    // 720 pt, and the canvas left of the margin is 680 at
                    // the default window. A view that demands more than it
                    // is offered gets it anyway and is CENTRED in the space,
                    // so the capsule overhung by 20 pt at each end and the
                    // window clipped the left one: the readout read `UBQ`
                    // for `1UBQ` and the command bar's placeholder read `nd
                    // residue number` for `find residue number`.
                    //
                    // **AND THE MAXIMUM IS GONE: IT MATCHES THE SEQUENCE
                    // PANEL.** Marc, 2026-11-29: *"make the command and
                    // find bottom glass panel the same width as the
                    // sequence panel"*. The 720 pt cap made the two glass
                    // surfaces at the bottom of the window two different
                    // widths, centred on each other, which is the
                    // "inconsistent border shapes and sizes" fable's review
                    // counted and the one place two panels sit directly one
                    // above the other where the mismatch is unmissable.
                    //
                    // `Shell.capsuleMaxWidth` stays where it is, because a
                    // command bar the full width of a 27-inch display IS
                    // unreadable — on a window wider than the panel it is
                    // still the limit. The sequence panel is the narrower
                    // of the two at every ordinary window size, so it wins,
                    // and the strip's own spacing gives the gap between.
                    .frame(maxWidth: .infinity)
                    .background(GeometryReader { geo in
                        Color.clear
                            .onAppear {
                                InteractionTest.commandCapsule =
                                    geo.frame(in: .global)
                            }
                            .onChange(of: geo.frame(in: .global)) { _, f in
                                InteractionTest.commandCapsule = f
                            }
                    })
                    .glassSurface(
                        theme,
                        radius: CGFloat(Shell.capsuleCornerRadius),
                        opacity: 0.92)
                        // Typing is what asks for completions. Not
                        // `onChange` of the compiled echo: the list has
                        // to keep up with the characters, and compiling
                        // happens on Return.
                        .onChange(of: utterance) { _, _ in
                            updateCompletions()
                        }
                }
                .padding(CGFloat(IconMetrics.gridUnit))
                .background(GeometryReader { g in
                    Color.clear.preference(key: BottomStripHeightKey.self,
                                           value: g.size.height)
                })
    }

    private func onShellAppear() {
        _ = GAWPApp.argvEcho
        // **READ BEFORE ANYTHING CAN WRITE IT.**
        //
        // The notice below used to read the recovery file where it is
        // ANNOUNCED, at the end of this function — after `--open` has opened
        // its file, which replays its statements, each of which calls
        // `writeRecovery`. So opening any `.gawp` file produced:
        //
        //     An unsaved session from last time is still here: 6
        //     statement(s), 1hho. File ▸ Recover Last Session brings it back.
        //
        // about the file that had just been opened, written four hundred
        // milliseconds earlier by this same launch, and "Recover Last
        // Session" would have offered back what was already on screen. A
        // confident sentence about the user's own work, and wrong: R2's
        // plausible wrong answer in the one place a person cannot check it
        // without reading the container.
        //
        // The file at LAUNCH is the only thing that can be a session from
        // last time, so it is read here, once, before any of it runs.
        let sessionAtLaunch: [String]? = Self.recoveryBase.flatMap {
            SessionRecovery.read(in: $0)
        }
        // **AN INSTRUMENT FOR TIER 2, which had none.**
        //
        // The translator is reachable only from the command bar, because
        // it OFFERS a sentence and a script cannot accept an offer —
        // `--script` correctly refuses freeform English instead. That
        // left the app's only on-device model with no way to exercise it
        // outside a human typing, which is how `translate:` went unfilled
        // for three phases in the first place.
        //
        // `--translate "<english>"` runs the SAME call the command bar
        // makes, prints what it would offer, and exits. It says
        // `unavailable` rather than failing when Apple Intelligence is
        // off or the model is still downloading, because that is an
        // ordinary state and not an error.
        // **`--picktest` CLICKS THE MIDDLE OF THE FIGURE.**
        //
        // The interaction test can post a click and confirm the viewport
        // receives it, but says plainly that its synthetic drags never
        // reach SwiftUI — so nothing exercised PICKING itself. Moving
        // picking off a second offscreen render and onto the live ID
        // buffer is exactly the change that needs an instrument: the app
        // still compiles, still runs at 60 fps, and would simply never
        // select anything again.
        //
        // Waits for frames to have been drawn, because the live ID
        // buffer does not exist until one has.
        // `--seqcolour figure|chemistry` sets the chrome toggle, so the
        // two modes can be rendered and compared without a pointer.
        // **`--sitetest` CLICKS A SITE MARKER THROUGH THE REAL HANDLER.**
        //
        // A marker that draws and does not select is this project's
        // commonest defect, and a screenshot cannot tell the two apart.
        // So this finds the first marked column, sends it through
        // `handleRibbon` exactly as a pointer would, and prints what ended
        // up selected and which line got written.
        // `--chrome script|sequence|focus` fires a chrome toggle through
        // the SAME channel the menu item uses, then prints what is on
        // screen. A toggle that flips a flag no view reads looks identical
        // from outside, and that is this project's commonest defect.
        if let i = CommandLine.arguments.firstIndex(of: "--chrome"),
           i + 1 < CommandLine.arguments.count {
            let which = CommandLine.arguments[i + 1]
            // **BEFORE THE SHOT, NOT AFTER IT.** At 2.5 s the storeshot had
            // already been written and the app had exited, so the image
            // showed the chrome the toggle was supposed to have hidden and
            // the instrument printed nothing at all. With a shot coming,
            // flip it on the next runloop turn.
            let delay = CommandLine.arguments.contains("--storeshot")
                ? 0.2 : 2.5
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                let before = "script=\(scriptVisible)"
                    + " sequence=\(sequenceVisible)"
                    + " contextBar=\(contextBarVisible)"
                print("chrome    before  " + before)
                switch which {
                case "script":   requests.toggleScript += 1
                case "sequence": requests.toggleSequence += 1
                case "focus":    requests.toggleFocus += 1
                default:
                    print("chrome    unknown toggle \(which)"); exit(2)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    let after = "script=\(scriptVisible)"
                        + " sequence=\(sequenceVisible)"
                        + " contextBar=\(contextBarVisible)"
                    print("chrome    after   " + after)
                    // With `--storeshot` the point is to SEE the result,
                    // so leave the app running and let the shot be taken.
                    if !CommandLine.arguments.contains("--storeshot") {
                        exit(before == after ? 1 : 0)
                    }
                }
            }
        }
        // `--say <statement>` submits one statement three seconds after
        // launch, through the path the command bar and every menu item
        // use. A script handed to `--open` is applied while the scene is
        // first built; this is the only way for `shots.sh` to photograph
        // something that happens AFTER the figure is on screen, and the
        // selection outline is such a thing: it was verified on a traced
        // frame on 2026-12-01 with this, having been unobservable in every
        // launch-script screenshot before.
        if let i = CommandLine.arguments.firstIndex(of: "--say"),
           i + 1 < CommandLine.arguments.count {
            let line = CommandLine.arguments[i + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                FileRequests.shared.statementRequested = line
            }
        }
        // `--find <query>` runs a ⌥⌘F search and prints what it matched
        // and what Return would submit, so the resolver can be exercised
        // against a real structure's real ribbon rather than a fixture.
        if let i = CommandLine.arguments.firstIndex(of: "--find"),
           i + 1 < CommandLine.arguments.count {
            let q = CommandLine.arguments[i + 1]
            // Before the shot, for the same reason `--chrome` is: at 3 s
            // the image had already been written, so the outlines the
            // instrument exists to show were never in it.
            let d = CommandLine.arguments.contains("--storeshot") ? 0.2 : 3.0
            DispatchQueue.main.asyncAfter(deadline: .now() + d) {
                searchQuery = q
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    guard let r = searchResult else {
                        print("find      no ribbon"); exit(2)
                    }
                    print("find      \"\(q)\" -> \(r.summary)"
                          + ", columns \(r.columns.prefix(8))")
                    print("find      Return: " + (r.statement ?? "(nothing)"))
                    // **AND NOW ACTUALLY PRESS IT.** See `submitSearch`.
                    // Printing the statement proved the reading; running
                    // it is what proves the select and the zoom, which
                    // are the other two thirds of what this box is for.
                    // The ruler highlight is `outlined:`, driven off the
                    // same `searchResult`, so the columns printed above
                    // ARE the highlight.
                    let fired = submitSearch()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        print("find      script   "
                              + scene.scene.script.suffix(2)
                                .joined(separator: " | "))
                        if !CommandLine.arguments.contains("--storeshot") {
                            exit(r.columns.isEmpty || !fired ? 1 : 0)
                        }
                    }
                }
            }
        }
        // `--printscript` prints the script the app actually holds, which
        // is the only way to compare what the margin SAYS with what the
        // renderer DID without reading pixels.
        // `--seqwindow` prints the panel's window and the cell width it
        // implies, which is the only way to tell "windowed but still
        // unreadable" from "not windowed" — they look identical.
        // `--run "<statement>"` submits one line through the real
        // `submit`, the same path the command bar uses, after the
        // structure has loaded. Repeatable, so a figure can be built up.
        //
        // Added because verifying anything that needs a STATEMENT — a
        // measurement drawn, a selection styled — had no route: `--script`
        // and `--open` are mutually exclusive at launch, and `--script`
        // was running the load and stopping.
        let runs = CommandLine.arguments.enumerated().compactMap {
            i, a -> String? in
            guard a == "--run", i + 1 < CommandLine.arguments.count else {
                return nil
            }
            return CommandLine.arguments[i + 1]
        }
        if !runs.isEmpty {
            // **WAIT FOR THE STRUCTURE, DO NOT GUESS A DELAY.**
            //
            // Two fixed delays were tried and both were wrong in opposite
            // directions: 2.0 s ran after the `--storeshot` had already
            // been written, and 0.4 s ran before the structure had
            // loaded, so `show the protein as surface` had no subject and
            // was refused — and the image showed a cartoon, which looks
            // exactly like the statement having done nothing.
            //
            // A structure either is there or is not, so ask.
            func runWhenReady(_ attempt: Int) {
                guard structure != nil || attempt > 40 else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        runWhenReady(attempt + 1)
                    }
                    return
                }
                // One at a time, each reported as it lands, so a slow
                // statement is visible as the one that stopped the log
                // rather than as thirty statements that never reported.
                for line in runs {
                    let before = scene.scene.script.count
                    submit(line)
                    let after = scene.scene.script.count
                    // **ACCEPTED IS NOT THE SAME AS DID SOMETHING.** A
                    // statement that parses, scripts, and changes no
                    // pixel is this project's commonest defect. The
                    // renderer's own notices are the evidence it acted.
                    let notes = rendererNotices[max(0, after - 1)]?.count ?? 0
                    var l = "ran       "
                    l += after > before ? "ok  " : "NONE"
                    l += "  notes \(notes)  "
                    l += line
                    FileHandle.standardError.write(Data((l + "\n").utf8))
                }
                if ProcessInfo.processInfo
                    .environment["GAWP_ARGV_DEBUG"] != nil {
                    for (i, l) in scene.scene.script.enumerated() {
                        print("after     \(i + 1). \(l)")
                    }
                    print("after     measurements: \(measurements.count)"
                          + ", pairs: \(measurements.reduce(0) { $0 + $1.pairs.count })")
                }
            }
            runWhenReady(0)
        }
        // **THE APP'S OWN ⌘E, DRIVEN.** See `exportDestination` and the
        // panel branch in `performExport`: this is the only way an
        // unattended run reaches that function at all, and it reached it
        // for the first time on 2026-11-29.
        if let destination = HarnessExport.destination() {
            func exportWhenReady(_ attempt: Int) {
                // The same rule as `--run`: ask, do not guess a delay.
                guard structure != nil || attempt > 40 else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        exportWhenReady(attempt + 1)
                    }
                    return
                }
                requests.exportRequested = true
                // Long enough for a settled render and a path trace, and
                // then the file is reported rather than assumed: the whole
                // point is that a silent failure here used to look like a
                // success.
                DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) {
                    let fm = FileManager.default
                    let size = (try? fm.attributesOfItem(
                        atPath: destination.path)[.size] as? Int) ?? nil
                    guard let size, size > 0 else {
                        FileHandle.standardError.write(Data(
                            "export    NOT WRITTEN \(destination.path)\n"
                                .utf8))
                        exit(1)
                    }
                    print("export    wrote \(destination.lastPathComponent)"
                          + " · \(size) bytes")
                    exit(0)
                }
            }
            exportWhenReady(0)
        }
        if CommandLine.arguments.contains("--seqwindow") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                guard let r = ribbon else { print("seq       no ribbon"); exit(2) }
                guard let w = seqWindow else {
                    print("seq       NO WINDOW (total \(r.columns.count))")
                    exit(1)
                }
                var line = "seq       total \(w.total)"
                line += " window \(w.range.lowerBound)…\(w.range.upperBound)"
                line += " span \(w.range.count)"
                line += " whole \(w.isWholeChain)"
                print(line)
                exit(0)
            }
        }
        if CommandLine.arguments.contains("--printscript") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                for (i, l) in scene.scene.script.enumerated() {
                    print("script    \(i + 1). \(l)")
                }
                print("── the file that would be saved ──")
                for l in script.text().split(separator: "\n") {
                    print("file      \(l)")
                }
                for (at, ns) in rendererNotices.sorted(by: { $0.key < $1.key }) {
                    for n in ns { print("notice    [\(at)] \(n)") }
                }
                exit(0)
            }
        }
        if CommandLine.arguments.contains("--sitetest") {
            let d = CommandLine.arguments.contains("--storeshot") ? 0.3 : 3.0
            DispatchQueue.main.asyncAfter(deadline: .now() + d) {
                guard let r = ribbon else {
                    print("site      no ribbon"); exit(2)
                }
                guard let c = r.columns.firstIndex(where: { $0.site != nil })
                else {
                    print("site      no marker on this structure"); exit(1)
                }
                let label = r.columns[c].siteLabel ?? "?"
                handleRibbon(.click(c, .sequence))
                let sel = scene.scene.selected ?? "nothing"
                var note = "site      column \(c) [\(label)] -> "
                note += sel
                print(note)
                print("site      wrote: " + (script.cards.last?.line ?? "(none)"))
                // **AND WHAT THE PANEL NOW HIGHLIGHTS.** A selection of
                // two residues that lights up thirty-eight columns is the
                // defect a screenshot of a contiguous fixture cannot show.
                let cols = selectedSpan.sorted()
                // And whether the selection popover would appear, and
                // where. A popover anchored off-screen or behind the
                // camera is absent by design, and absent-by-design and
                // absent-by-defect look identical in a screenshot.
                if let a = selectionAnchor {
                    var p = "site      popover at "
                    p += String(format: "%.2f, %.2f", a.x, a.y)
                    print(p)
                } else {
                    print("site      popover ABSENT (no anchor)")
                }
                var band = "site      highlights \(cols.count) column(s): "
                band += cols.prefix(6).map(String.init).joined(separator: ",")
                print(band)
                // With a shot coming, stay alive so the selection and
                // its popover are in the image. `GAWP_STAY` keeps the app
                // up for a real screen capture, which is the only way to
                // see a control whose position needs the live engine.
                let stay = CommandLine.arguments.contains("--storeshot")
                    || ProcessInfo.processInfo.environment["GAWP_STAY"] != nil
                if !stay { exit(sel == "nothing" ? 1 : 0) }
            }
        }
        // **THE HELP PAGE, FOR A SCREENSHOT.** It sets the same
        // `showingHelp` the splash's link, the canvas's link and the Help
        // menu set — not a second way in. A flag that reached the page by
        // its own path would photograph something no click can produce,
        // which is what `--storeshot --script` did.
        if CommandLine.arguments.contains("--showhelp") {
            requests.showingHelp = true
        }
        if let i = CommandLine.arguments.firstIndex(of: "--seqcolour"),
           i + 1 < CommandLine.arguments.count,
           let c = SequenceColouring(
               rawValue: CommandLine.arguments[i + 1]) {
            // **AFTER THE FIRST LAYOUT, NOT DURING IT**, because
            // assigning here runs the `onChange` observer below, which
            // calls `submit` — a script mutation in the middle of the
            // first body evaluation.
            //
            // **THIS IS NOT THE FIX FOR THE NO-WINDOW CASE, and saying so
            // is the point of this comment.** `--expand` together with
            // `--seqcolour` brings the app up with no window at all when
            // `recovered.gawp` is absent, which is exactly the state
            // `shots.sh` arranges, so no screenshot can combine an
            // expanded panel with a forced ruler colouring. Measured
            // 2026-12-04: the main thread is IDLE in the event loop, not
            // spinning and not blocked, and no crash report is written —
            // the window is simply never created. Deferring to the next
            // turn of the run loop does not change it, nor does half a
            // second. Either flag alone is fine, and so is `--expand`
            // with `--showhelp`, which publishes from the same place.
            //
            // The deferral stays because publishing during `onAppear` is
            // worth avoiding on its own. It is not a fix for the above.
            DispatchQueue.main.async {
                requests.sequenceColouringChosen = true
                requests.sequenceColouring = c
            }
            if ProcessInfo.processInfo.environment["GAWP_ARGV_DEBUG"] != nil {
                // And whether the figure's colours actually reach the
                // row: a toggle that reads an empty table silently
                // falls back to chemistry and looks like it does
                // nothing.
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                    // Built in steps: a `+` inside an interpolation
                    // inside a closure is where this file's
                    // type-checker budget runs out, every time.
                    let engine = CanvasWorkspace.Engine.current
                    let table = engine?.scene?.ribbonResidueColours
                    var note = "seqcolour \(c.rawValue)"
                    note += " · figure colours: "
                    note += table?.count.description ?? "none"
                    // **AND WHICH COLOURS.** A count cannot tell two
                    // colourings apart: `colour the protein by chain` and
                    // `by B-factor` both report 46 on crambin, so the
                    // instrument could not see the defect it was written
                    // for. The first eight palette indices can.
                    if let t = table, !t.isEmpty {
                        note += " · first: "
                        note += t.prefix(8).map(String.init)
                            .joined(separator: ",")
                    }
                    note += "\n"
                    FileHandle.standardError.write(Data(note.utf8))
                }
            }
        }
        if CommandLine.arguments.contains("--picktest") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                guard let e = CanvasWorkspace.Engine.current else {
                    print("pick      no engine"); exit(2)
                }
                let (w, h) = e.host.drawableSize
                guard w > 0, h > 0 else { print("pick      no drawable"); exit(2) }
                // **THE MIDDLE OF THE FIGURE, which is what this says
                // it clicks.** It clicked the middle of the DRAWABLE.
                //
                // Those are different points. The viewport is laid out
                // behind the whole window and the figure is fitted into
                // the part of it no panel covers, so the two are hundreds
                // of pixels apart: on 1ATP at a 960 x 672 window the
                // figure's centroid is (695, 435) in drawable pixels and
                // the drawable's centre is (960, 672). With a 24 px
                // tolerance the instrument answered "nothing" and meant
                // "the figure is not where I looked" — the answer to a
                // question nobody asked, from the instrument written
                // because picking "would simply never select anything
                // again" and no other check would notice.
                //
                // The gate had not reached this stage in weeks: the
                // interaction check ahead of it failed first. Found and
                // fixed 2026-12-11, the same day as the same mistake in
                // `viewportTakesClick` and in the click check's search.
                let centroid = e.renderer.liveAtomCentroid()
                    .flatMap { $0.count > 0 ? $0 : nil }
                let x = centroid.map { Int($0.x.rounded()) } ?? Int(w) / 2
                let y = centroid.map { Int($0.y.rounded()) } ?? Int(h) / 2
                let aim = centroid.map {
                    "the figure's middle, \($0.count) atom pixels"
                } ?? "the drawable's middle — NO atom pixels were drawn, "
                    + "so this measures whether anything rendered at all"
                print("pick      drawable \(Int(w))x\(Int(h)), "
                      + "aiming at \(aim)")
                if let atom = e.renderer.pickLive(x: x, y: y, tolerance: 24) {
                    print("pick      \(x),\(y) -> atom \(atom)")
                    exit(0)
                }
                print("pick      \(x),\(y) -> nothing")
                exit(1)
            }
        }
        // `--menu "<title>"` fires the catalogue item of that name
        // through the real channel, so the menu bar can be exercised
        // without a pointer. The alternative is believing it works.
        if let i = CommandLine.arguments.firstIndex(of: "--menu"),
           i + 1 < CommandLine.arguments.count {
            let want = CommandLine.arguments[i + 1]
            // **BY PATH FIRST, THEN BY LEAF TITLE.** Leaf titles were
            // unique while the catalogue was four flat arrays; once
            // nouns moved into submenus, "Sticks" became three items and
            // "Cartoon" two. The path — "Show Protein as Sticks" — names
            // one, and reads as the sentence it writes.
            guard let c = MenuCatalogue.paths.first(where: {
                $0.path.caseInsensitiveCompare(want) == .orderedSame
            })?.command ?? MenuCatalogue.all.first(where: {
                $0.title.caseInsensitiveCompare(want) == .orderedSame
            }) else {
                // stderr, for the reason given at the `draft` line:
                // stdout is block-buffered into a redirected file and
                // the harness ends these runs with `kill -9`. This one
                // has always been read by `ci.sh`, and survived only
                // because the app is chatty enough to overflow 4 KB.
                FileHandle.standardError.write(
                    Data("menu      no item called \(want)\n".utf8))
                exit(2)
            }
            FileHandle.standardError.write(
                Data("menu      \(c.title) -> \(c.sentence)\n".utf8))
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                requests.statementRequested = c.sentence
            }
        }
        if let i = CommandLine.arguments.firstIndex(of: "--translate"),
           i + 1 < CommandLine.arguments.count {
            let request = CommandLine.arguments[i + 1]
            Task {
                guard OnDeviceTranslator.isAvailable else {
                    print("translate unavailable — the system model is "
                          + "off or still downloading")
                    exit(0)
                }
                let line = await OnDeviceTranslator.suggestion(
                    for: request,
                    verbs: GrammarVocabulary.verbs,
                    entities: GrammarVocabulary.entities,
                    styles: GrammarVocabulary.styles,
                    decorations: GrammarVocabulary.decorationHeads,
                    flags: GrammarVocabulary.flags,
                    validate: { (try? Canon.parse($0))?.render() })
                print("translate \(request)")
                print("       -> \(line ?? "(nothing usable)")")
                exit(line == nil ? 2 : 0)
            }
        }
        // `--open` TAKES A SCRIPT TOO, through the same dispatch a
        // double-click uses. Two routes to "open this file" that
        // disagreed about what a `.gawp` file is would be the divergence
        // this app keeps finding one layer down.
        if let a = launchAccession {
            // Resolved the same way a typed `load` resolves it, so
            // `--open demo` finds the script that ships in the bundle
            // and `--open 1ubq` finds the structure. A path that is
            // neither falls through to the structure reader, which says
            // what went wrong.
            let url = Self.locate(a)
                ?? URL(fileURLWithPath: (a as NSString).expandingTildeInPath)
            // **ONE DISPATCH, NOT A SECOND LIST OF EXTENSIONS.**
            //
            // This tested for `gawp` and sent everything else to
            // `loadStructure`, so `open(_:)` — which knows about scripts,
            // density maps and now PyMOL — was reachable by double-click
            // and not by `--open`. Adding `.pml` to `open(_:)` therefore
            // did nothing on the command line, and the app loaded no
            // structure while reporting no error.
            //
            // The comment two lines above already said the two routes
            // must agree: "Two routes to 'open this file' that disagreed
            // about what a `.gawp` file is would be the divergence this
            // app keeps finding one layer down." They disagreed about
            // every OTHER file.
            if FileManager.default.fileExists(atPath: url.path) {
                open(url)
            } else {
                loadStructure(named: a)
            }
        }
        // A file double-clicked BEFORE the window existed is already
        // waiting here; without this it is silently dropped and the app
        // opens empty, which is the bug this whole path exists to fix.
        if let url = requests.toOpen { open(url) }

        // **`--out` AFTER `--open`, SO THE DROP PATH CAN BE LOOKED AT.**
        //
        // `--out` was handled only in the `--script` harness, so every
        // check of the path a USER takes — dropping a file, double
        // clicking one, ⌘O — could see the atom count and nothing else.
        // Opening a translated PyMOL script loads the structure and then
        // runs each translated line; whether the styling in those lines
        // reached the figure was not observable from outside at all.
        //
        // Only when `--script` is absent: with both, the script harness
        // owns the figure and writing twice would race it.
        if requests.toOpen != nil || CommandLine.arguments.contains("--open"),
           !CommandLine.arguments.contains("--script"),
           let i = CommandLine.arguments.firstIndex(of: "--out"),
           i + 1 < CommandLine.arguments.count {
            let path = CommandLine.arguments[i + 1]
            Task { @MainActor in
                // After the open has run its statements, which for a
                // `.pml` or a `.gawp` is several passes of compile/run.
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                do {
                    try writeScriptFigure(to: path)
                    print("figure    wrote \(path)")
                } catch {
                    FileHandle.standardError.write(
                        Data("figure    could not render: \(error)\n".utf8))
                }
                exit(0)
            }
        }
        if launchSurface, let parsed = try? Canon.parse(
            "show the protein as surface") {
            // Applied to the scene only. The canvas follows through its
            // own `onChange(of: sceneState.script.count)` — reaching into
            // the engine from here would be a second route into the
            // viewport, which is the thing SceneRenderer exists to stop.
            _ = scene.apply(parsed)
        }
        // **`--script <file>` RUNS STATEMENTS THROUGH THE APP'S OWN
        // PIPELINE AND REPORTS WHAT EACH ONE DID.**
        //
        // Every instrument this project had drove `gawp-cli`, which
        // shares the libraries and NOT the wiring. That is exactly where
        // this app's defects live: `with shadows` drew nothing, the
        // lasso drew nothing, `align` never applied its transform,
        // `compute` was answered with "Not understood" while the CLI
        // printed the number. Each was reachable from the CLI and dead
        // in the app, and each was found by hand.
        //
        // This goes through `submit(_:)` -- the same function the
        // command bar calls -- so what it exercises is the app's real
        // path, and a line that parses but changes nothing here shows up
        // as a statement with no effect rather than as silence.
        if let path = scriptPath {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                runScriptFile(path)
            }
        }
        // **THE GPU CLOCK RUNS IN THE APP, not only under `--frametest`.**
        //
        // `gpuTimeSink` was attached inside `runFrameTest` and nowhere
        // else, so an ordinary session recorded no frame times at all and
        // the GPU meter in the margin had nothing to draw. The meter said
        // nothing rather than inventing a zero, which is correct of it and
        // is also how this was found: the panel simply was not there.
        //
        // Harmless while the only reader was a benchmark that attached its
        // own sink. A reader in the margin needs the clock running whenever
        // the app is drawing.
        if ImpostorRenderer.gpuTimeSink == nil {
            ImpostorRenderer.gpuTimeSink = { t, n in
                Task { @MainActor in FrameCounter.shared.recordGPU(t, samples: n) }
            }
        }
        if let seconds = frametestSeconds { runFrameTest(for: seconds) }
        // **AND THE SESSION NOBODY SAVED, SAID ONCE.**
        //
        // A line on the first card rather than a replay: the splash is
        // deliberate and reopening a session silently would change what GAWP
        // does when it starts. Named, because "a session was recovered" is
        // not information — the question anyone has is whether it is the
        // session they care about.
        //
        // Nothing is said when there is nothing to recover, which is the
        // ordinary case and the one where a line would be noise.
        if let lines = sessionAtLaunch,
           !CommandLine.arguments.contains("--screenshot"),
           !CommandLine.arguments.contains("--storeshot") {
            note("An unsaved session from last time is still here: "
                 + "\(SessionRecovery.describe(lines)). File ▸ Recover Last "
                 + "Session brings it back.")
        }
    }

    private func recordNotices(_ lines: [String]) {
        guard !lines.isEmpty else { return }
        let at = max(0, scene.scene.script.count - 1)
        // **DE-DUPLICATED.** The scene applies more than once for one
        // statement — composing peers drains the notices again — so the
        // same consequence arrived twice and the margin printed it twice.
        var all = rendererNotices[at] ?? []
        for line in lines where !all.contains(line) { all.append(line) }
        rendererNotices[at] = all
    }

    /// The figure's own colour per RESIDUE, as palette indices, when the
    /// row is set to mirror it.
    ///
    /// Read from the engine's built scene rather than recomputed here: the
    /// renderer decides what colour a residue is, and a panel that worked it
    /// out a second way would disagree with the picture it sits under.
    ///
    /// **PUSHED, NOT PULLED.** This read
    /// `CanvasWorkspace.Engine.current?.scene?.ribbonResidueColours` — a
    /// static weak var, which SwiftUI does not observe. So the row re-read
    /// the table only when some OTHER observed state happened to change,
    /// and recolouring the figure left the sequence row showing the colours
    /// of the figure before it. Marc, 2026-11-27: *"Figure colors is not
    /// toggling the sequence ruler colors"*. The canvas now pushes them on
    /// every apply through `onRibbonColours`, which is observed state and
    /// redraws the row.
    private var figureResidueColours: [UInt8]? {
        switch requests.sequenceColouring {
        case .figure:
            break
        // **THE FIGURE'S COLOURS ONLY WHILE THE FIGURE IS IN THAT SCHEME.**
        //
        // `.figure` means "mirror whatever the script says", so any colour
        // statement will do and no check is possible. `.bfactor` names ONE
        // quantity, and the row's label then promises which one: click
        // B-factor, then type `colour the protein by chain`, and the
        // renderer's per-residue indices are chain colours. Handing those
        // to a row labelled B-factor would put a wrong key under a right
        // picture, which is the one thing a legend must never do.
        //
        // `scriptColourMode` is the button-to-sentence map read backwards,
        // the same map the button writes forwards, so this cannot drift
        // from what clicking it actually does.
        case .bfactor:
            guard scriptColourMode == .bfactor else { return nil }
        default:
            return nil
        }
        return ribbonColours.isEmpty ? nil : ribbonColours
    }

    /// The figure's per-residue colours, as the canvas last applied them.
    @State private var ribbonColours: [UInt8] = []
    /// And the ramp they index, pushed from the same places for the same
    /// reason: two lookups of "which ramp" is how the row and the figure
    /// come to disagree.
    @State private var ribbonScale: Ramp?
    /// Measured, not assumed. See `BottomStripHeightKey`.
    @State private var bottomStrip: CGFloat = 0

    // MARK: - What is on screen (Fable steps 5 and 6)

    /// **THE OVERLAY BUDGET, AS STATE RATHER THAN AS A HABIT.**
    ///
    /// Fable's written rule: "at most three persistent things sit on the
    /// viewport, none in the top half", and "any new overlay has to
    /// displace one of these". These three toggles are what lets a reader
    /// spend the budget differently from the default.
    ///
    /// **CHROME, NOT SCENE**, by Fable's own test: *would the exported
    /// figure, or the session on reload, differ?* Hiding the script does
    /// not change the figure, so none of these writes a sentence and none
    /// is restored from one. An exported figure is identical either way.
    @State private var showScript = true
    @State private var showSequence = true
    /// What is actually shown, once Focus mode has had its say. Every
    /// site reads these rather than the raw toggles, so Focus mode cannot
    /// be half-applied by a view that forgot about it.
    private var scriptVisible: Bool { showScript && !focusMode }
    private var sequenceVisible: Bool { showSequence && !focusMode }
    /// The context bar is chrome too, and in the top half, which is the
    /// half Fable's rule protects most.
    private var contextBarVisible: Bool { !focusMode }

    /// What the reader had before Focus mode, restored on the way out.
    /// **⌥⌘F — FIND RESIDUE OR MOTIF.** Fable step 4: "searches by number
    /// ("170"), name ("E170") or motif ("DFG", "GxGxxG"); matches are
    /// outlined and Return selects them."
    ///
    /// Chrome: typing in it changes nothing and an export is identical
    /// either way. Return is what writes a sentence, and the sentence is
    /// the selection, not the search.
    /// **WHICH PART OF THE CHAIN THE PANEL IS SHOWING.** Fable step 4's
    /// zoom, with the minimap that makes it navigable. Nil until the panel
    /// has a width to measure against; a chain that fits at a readable
    /// size is never windowed and behaves exactly as it did before.
    ///
    /// Chrome: an exported figure does not carry the sequence panel at
    /// all, so scrolling it writes no sentence.
    /// Script ids of `load` statements already appended during this run,
    /// so the final append loop does not add them a second time.
    /// Which subject the margin is filtered to, if any. Chrome: it
    /// changes which lines are legible, not which ran.
    @State private var marginFilter: String?

    @State private var loadedInThisRun: [Int] = []

    /// Statements undo has removed, newest last. Cleared by any new
    /// statement — see `redoLastStatement`.
    @State private var redoStack: [Statement] = []

    /// The last mutation's report, for the answer line.
    @State private var lastMutation: Mutation.Report?

    @State private var seqWindow: SequenceWindow?
    /// Whether the span on screen is one the user asked for rather than
    /// one the panel fitted. See the zoom handlers.
    @State private var seqWindowZoomed = false

    @State private var searchQuery = ""
    @FocusState private var searchFocused: Bool

    @State private var focusRestoreScript = true
    @State private var focusRestoreSequence = true

    /// Focus mode: the figure and nothing else. ⇧⌘F.
    ///
    /// Not a fourth independent toggle — it OVERRIDES the other two while
    /// it is on and restores them when it goes off, so leaving Focus mode
    /// puts the window back as the reader had it rather than at some
    /// default they never chose.
    @State private var focusMode = false
    /// The axis the figure is turning about, or nil when it is still.
    @State private var spinAxis: SIMD3<Float>?
    /// **EVERY STRUCTURE THE SCRIPT LOADED, not just the latest.**
    ///
    /// The app held ONE `structure`, so a second `load` replaced the first
    /// and `align`, `compare` and every cross-structure phrase were
    /// impossible — while `StructureSet`, `Alignment`, `PlacedStructure` and
    /// `SceneRenderer`'s own `peers:` parameter all existed in libraries the
    /// app already linked. `gawp-cli` has composed multi-structure figures
    /// since task 1.11.
    ///
    /// `structure` stays as the CURRENT member so nothing else in this file
    /// changes: this is additive, and the single-structure path that 34
    /// acceptance checks depend on is untouched.
    @State private var structures = StructureSet()
    /// Load order, because composition draws the first member and then the
    /// rest over it — and a set is unordered.
    @State private var memberOrder: [String] = []
    /// Alignments by mobile member, which ride as instance transforms. A
    /// transform, never a moved coordinate: that is what makes `unalign` a
    /// deletion rather than an inverse, and therefore exact.
    /// `StructureAlignment`, because SwiftUI declares its own `Alignment`
    /// and the module name cannot disambiguate it — `GAWPData` is an enum
    /// inside the module of the same name, so `GAWPData.Alignment` resolves
    /// to a member of the enum. The alias lives beside the type.
    @State private var alignments: [String: StructureAlignment] = [:]
    /// Subjects a loaded script asked to recompute. See `FrozenRecords`:
    /// collected in a PRE-PASS because `re-resolve` comes after the line it
    /// refers to, and the app runs statements one at a time.
    @State private var reResolved: Set<String> = []

    @State private var pendingMeasurement: String?
    /// The density map, opened like a structure and passed to the canvas.
    @State private var volumeMap: VolumeMap?
    /// Which kind the map in `volumeMap` is, when GAWP fetched it — so
    /// asking for the other one fetches rather than redrawing this one at
    /// the other one's contour, which would be a difference map's colours
    /// over a 2mFo-DFc map's data.
    @State private var fetchedMapKind: MapKind?
    @State private var mapFetchInFlight = false
    /// Where the open map came from, and the sharpening it was built with.
    ///
    /// **`sharpen the map by −50 Å²` was ignored by the app.** Sharpening is
    /// applied during the FFT, not afterwards, so honouring it means
    /// transforming the reflections again — which needs the file the map came
    /// from. The CLI has always passed `scene.mapSharpenB` into the
    /// transform; the app opened every map at 0 and said nothing.
    @State private var mapURL: URL?
    @State private var mapSharpenB: Float = 0

    /// **A tool click is a way of typing, not a way around typing.**
    ///
    /// §1 allows no state change without a script line, so a tool that
    /// changes the figure runs the statement it means through the same
    /// command layer a typed line goes through — and the line appears in the
    /// script, editable and regenerable, exactly as if the user had written
    /// it. That is what makes a button legitimate in this app.
    ///
    /// A mode changes what a drag does rather than what the figure is, and
    /// needs no line — the same exemption the camera has.
    private func useTool(_ tool: Shell.Tool) {
        guard let line = tool.statement(subject: subjectForTools) else {
            toolMode = tool
            // LOUD rather than a mode that silently does nothing. `select` is
            // what a viewport click already does; the other two are named in
            // §2's rail and have no gesture behind them yet, and a tool that
            // looks armed and is not is worse than one that says so.
            // SAYS WHAT THE MODE DOES, now that both do something.
            //
            // These read "lasso: not built" and "measure: not built on the
            // rail" until 2026-11-22, which was true and is no longer: both
            // are wired to gestures. A message that was honest when written
            // and is now false is worse than none, because a tester believes
            // it and stops trying.
            // **THE HINT IS THE LINE NOW, NOT A CARD.**
            //
            // These were `note(…)`, which posts a card titled "Data"
            // carrying a chip reading `computed · network` — a mode hint
            // filed as a data result, floating over the figure until three
            // more cards pushed it off. The armed-tool level says the same
            // thing above the input, stays for exactly as long as the tool
            // is armed, and updates when the first operand is picked, which
            // a card could never do.
            //
            // See `overlayLine`: the text lives in `OverlayLine` so the
            // sentence a tool volunteers is in the same place as the rule
            // about when it is shown.
            return
        }
        utterance = line
        compile()
        run()
    }

    /// Which polymer the rail's style tools name.
    ///
    /// `the protein` selects nothing in a B-DNA duplex, which is how the
    /// load defaults went wrong once already. The rail asks the same helper
    /// they do.
    private var subjectForTools: String {
        guard let s = structure else { return "the protein" }
        return LoadDefaults.polymerSubject(s)
    }

    /// **MAKE THE SCRIPT MATCH THE RESIDUES A CLICK HAS OPENED.**
    ///
    /// Marc, 2026-11-27: a click shows a residue's atoms, a second click
    /// takes them away, ⌘-click opens several. The canvas decides WHICH
    /// residues those are (see `CanvasWorkspace.clickSelect`); this is what
    /// makes the script say so.
    ///
    /// **ADDING IS A STATEMENT AND REMOVING IS A DELETION**, which is not
    /// an asymmetry but the only version of this that keeps §1. A residue
    /// opening is a thing the user asked for, so it goes through `submit`
    /// like any other sentence and lands in the script, the margin and the
    /// export. A residue CLOSING is the removal of that sentence: GAWP has
    /// no per-style hide — `hide residue 45 of chain A` would take the
    /// residue out of the cartoon as well, leaving a hole in the ribbon —
    /// so the honest inverse of "show this as sticks" is "that line is not
    /// in the script any more". It is the same operation the script
    /// workspace's own delete control performs, and `rebuildFromScript`
    /// replays what is left.
    /// Five consecutive polymer residues a little way into the first
    /// chain, for the interaction harness. See `InteractionTest
    /// .someResidues`.
    static func someResidues(of s: Structure) -> String? {
        let polymer = (0..<s.residues.count).filter {
            s.residues[$0].isObserved
                && s.entities[s.residues[$0].entityID]?.type == .polymer
        }
        guard polymer.count >= 30 else { return nil }
        let chain = s.residues[polymer[20]].chainIndex
        let run = polymer[20..<25].filter {
            s.residues[$0].chainIndex == chain
        }
        let phrases = ResiduePhrase.ofResidues(Array(run), in: s)
        return phrases.isEmpty ? nil : ResiduePhrase.listed(phrases)
    }

    private func setOpenResidues(_ wanted: [String]) {
        let shown: [(id: Int, phrase: String)] = script.cards.compactMap {
            let st = $0.statement
            guard st.verb == .show,
                  st.modifiers.contains(where: {
                      $0.kind == .asStyle && $0.canonical == "as sticks"
                  }),
                  let text = st.object?.text,
                  text.hasPrefix("residue ") else { return nil }
            return ($0.id, text)
        }
        // **AND THE COLOUR CARDS THAT GO WITH THEM.**
        //
        // Marc: *"selected residues should display O=red, N=blue,
        // S=yellow etc as we do for ligands"*. Opening a residue wrote
        // the sticks and nothing else, so the atoms came up in whatever
        // the protein was wearing — one flat chain colour, with the
        // oxygens and nitrogens indistinguishable. A ligand is element
        // coloured on load; a residue you open to look at is the same
        // kind of close-up and deserves the same treatment.
        //
        // It is a second sentence rather than a special case in the
        // renderer, because §1 says the script is the state: the colour
        // survives a save, undo reaches it, and the line says what
        // happened.
        let coloured: [(id: Int, phrase: String)] = script.cards.compactMap {
            let st = $0.statement
            guard st.verb == .colour,
                  st.modifiers.contains(where: {
                      $0.kind == .byProperty && $0.canonical == "by element"
                  }),
                  let text = st.object?.text,
                  text.hasPrefix("residue ") else { return nil }
            return ($0.id, text)
        }
        // Closing first, so a plain click that replaces one residue with
        // another never has both drawn for a frame.
        var removed = false
        for card in shown + coloured where !wanted.contains(card.phrase) {
            if (try? script.delete(card.id)) != nil { removed = true }
        }
        if removed { rebuildFromScript() }
        for phrase in wanted where !shown.contains(where: {
            $0.phrase == phrase
        }) {
            submit("show \(phrase) as sticks")
        }
        for phrase in wanted where !coloured.contains(where: {
            $0.phrase == phrase
        }) {
            submit("colour \(phrase) by element")
        }
    }

    /// **UNDO TAKES THE LAST LINE BACK OUT AND REPLAYS THE REST.**
    ///
    /// Marc asked for it on 2026-11-27 having declined it the day before.
    /// There is nothing to invert: §1 makes the script the state and §6
    /// promises replay gives an identical figure, so dropping the line and
    /// replaying IS the undo. An inverse per verb would be twenty-five
    /// chances to be subtly wrong about a figure in the one way the user
    /// cannot check.
    ///
    /// `rebuildFromScript` is the same replay a script edit already uses —
    /// not a second path, which is how two routes to one state come to
    /// disagree.
    private func undoLastStatement() {
        guard let undone = script.undoLast() else {
            if script.cards.isEmpty {
                note("There is nothing to undo yet.")
            } else if script.canUndo == false {
                // The honest version of a greyed-out menu item: say which
                // line it is and why it stays.
                note("The last line is a `load`, and undo does not take a "
                     + "structure back out — the figure would then be one "
                     + "the script does not name. Close the window or load "
                     + "something else.")
            }
            return
        }
        redoStack.append(undone)
        rebuildFromScript()
        note("Undid `\(undone.render())`. ⇧⌘Z puts it back.")
    }

    /// Redo re-appends what undo removed, newest first.
    ///
    /// The stack is session state and lives here rather than in
    /// `ScriptWorkspace`: that type IS the script, and a script does not
    /// carry the lines that are not in it.
    ///
    /// **ANY NEW STATEMENT CLEARS IT**, which is what every editor does and
    /// the only safe rule: a redo applied after the script has moved on
    /// would put a line back into a figure it was never part of.
    private func redoLastStatement() {
        guard let again = redoStack.popLast() else {
            note("There is nothing to redo.")
            return
        }
        _ = script.append(again)
        rebuildFromScript()
        note("Redid `\(again.render())`.")
    }

    /// **THE STRUCTURE ON SCREEN IS THE FILE PLUS THE `mutate` LINES.**
    ///
    /// Marc chose `mutate` off fable's E.7 list on 2026-11-27, and it is the
    /// one verb in GAWP that changes coordinates. That is allowed because it
    /// has a statement behind it — but only if the atoms are a FUNCTION of
    /// the script, not a thing that happened once.
    ///
    /// So every mutation is re-derived from the file's own atoms, in script
    /// order, whenever the script changes. Undo a mutation and the residue
    /// comes back; edit the script and the figure follows; replay it in
    /// another session and the atoms are the same, because `Mutation` is
    /// deterministic. A mutation applied in place would outlive its own
    /// statement the first time somebody pressed ⌘Z.
    ///
    /// Each refusal is reported once, and the rest of the script still runs:
    /// a `mutate` naming a residue that is not there should not take the
    /// figure down with it.
    private func applyMutations() {
        guard let pristine else { return }
        let lines = scene.scene.script.compactMap { line -> Statement? in
            guard let st = try? Canon.parse(line), st.verb == .mutate
            else { return nil }
            return st
        }
        guard !lines.isEmpty else {
            // **A GUARD THAT COULD NOT FIRE FOR HALF THE MUTATIONS GAWP
            // MAKES.** It compared ATOM COUNTS, and a substitution of the
            // same size changes none: `mutate residue 45 of chain A to LEU`
            // on an ILE is seven heavy atoms either way. So undoing one of
            // those left the mutated residue in the coordinates with no
            // line in the script that accounts for it — the exact state
            // this function exists to prevent, for every mutation that
            // happens not to change the count. Found in fable's end-to-end
            // review, 2026-11-29.
            //
            // Asked of what was DONE rather than inferred from a number:
            // `mutationsApplied` is set where the coordinates are actually
            // replaced, so it cannot be true of a structure that was never
            // mutated or false of one that was.
            if mutationsApplied {
                mutationsApplied = false
                structure = pristine
                refresh(pristine)
            }
            return
        }
        var current = pristine
        // See the guard above and `mutationsApplied`: what was DONE, not a
        // count that a same-size substitution leaves unchanged.
        var changed = false
        for st in lines {
            guard let object = st.object,
                  let target = st.modifiers
                    .first(where: { $0.kind == .toTarget })?.operands.first
            else { continue }
            guard let sel = try? SelectionEngine(structure: current)
                    .resolve(object), sel.count > 0 else {
                problem("`\(st.render())` NOT APPLIED — "
                        + "`\(object.text)` is not in this structure.")
                continue
            }
            // ONE residue, which is what the sentence names. A mutation over
            // a range would be several statements, and saying so is better
            // than mutating the first of them and calling it done.
            var residues = Set<Int>()
            for a in sel.atomIndices {
                residues.insert(Int(current.atoms.residueIndex[a]))
            }
            // **TEN MODELS OF ONE RESIDUE ARE ONE RESIDUE, 2026-11-28.**
            //
            // An ensemble's residues are one per model, so `residue 45 of
            // chain A` resolves to ten of them and this guard refused with
            // "names 10 residues, and a mutation is one residue" — a true
            // sentence about the wrong thing, and the reason the ensemble
            // case never reached `Mutation`'s own refusal in the app at all.
            //
            // Grouped by what a reader calls a residue — chain, author
            // number, insertion code — so ten models of residue 45 are one
            // group and residues 45 AND 46 are two.
            let named = Set(residues.map { i -> String in
                let res = current.residues[i]
                let chain = current.chains[res.chainIndex].authAsymID
                return "\(chain)/\(res.authSeqID ?? -1)\(res.insCode ?? "")"
            })
            guard named.count == 1, let r = residues.sorted().first else {
                problem("`\(st.render())` NOT APPLIED — "
                        + "`\(object.text)` names \(named.count) residues, "
                        + "and a mutation is one residue. Write one line "
                        + "each.")
                continue
            }
            do {
                // Marc's ruling of 2026-11-28: all of them. Each model is
                // rebuilt at its own backbone — see `mutateEveryModel`.
                let (out, reports) = try Mutation.mutateEveryModel(
                    current, residue: r, to: target)
                current = out
                changed = true
                guard let report = reports.first else { continue }
                if reports.count > 1 {
                    let rotated = reports.filter(\.rotated).count
                    let clashing = reports.filter { !$0.clashes.isEmpty }.count
                    var said = "\(report.from)\(report.residue) → "
                        + "\(report.to) in each of \(reports.count) models"
                    if rotated > 0 {
                        said += " · \(rotated) rotated off the commonest "
                            + "rotamer to avoid a clash"
                    }
                    said += clashing == 0
                        ? " · no clashes in any model"
                        : " · clashes remain in \(clashing) of "
                            + "\(reports.count)"
                    note(said)
                } else {
                    note(report.summary)
                }
                lastMutation = report
            } catch let e as Mutation.Refusal {
                problem("`\(st.render())` NOT APPLIED — \(e.reason)")
            } catch {
                problem("`\(st.render())` NOT APPLIED — \(error)")
            }
        }
        // **WHETHER THESE ATOMS ARE THE FILE'S.** See the guard above: the
        // restore cannot be inferred from a count.
        mutationsApplied = changed
        structure = current
        refresh(current)
    }

    /// **TRUE WHEN THE COORDINATES ON SCREEN ARE NOT THE FILE'S.**
    ///
    /// Set where the atoms are replaced and read by the restore in
    /// `applyMutations`, which used to compare atom counts and therefore
    /// missed every same-size substitution.
    @State private var mutationsApplied = false

    /// Everything that has to follow a change of atoms: the ribbon, the
    /// derived annotations and the renderer's own geometry. Shared by the
    /// load path and by `applyMutations`, because a second copy of this list
    /// is how a mutant comes to be drawn with the original's ribbon.
    private func refresh(_ s: Structure) {
        derivedSites = DerivedAnnotations.all(in: s)
        ribbon = Self.ribbon(for: s)
        InteractionTest.residueOfAtom = s.atoms.residueIndex
        InteractionTest.residueNumber = s.residues.map {
            Int32($0.authSeqID ?? -1)
        }
        InteractionTest.someResidues = Self.someResidues(of: s)
        InteractionTest.polymerSubject = LoadDefaults.polymerSubject(s)
        // The viewport reloads its geometry off this. See the `onChange`.
        structureRevision += 1
    }

    private func rebuildFromScript() {
        // **AN EDIT IS AN ACT**, and `OverlayLine.clears(_:)` has said so
        // since it was written: the enum lists `.statement`, `.edit`,
        // `.escape` and `.click`, and the app consulted it for `.statement`
        // alone. Disabling a line and replaying the script leaves an answer
        // about the script as it WAS -- `11.58 Å` from a measurement whose
        // statement has just been switched off, sitting above the line that
        // no longer runs.
        //
        // `.click` needs no site of its own: §1 allows no state change
        // without a statement, so a click that changes anything arrives
        // through `submit`. `.escape` is the line's own Dismiss control.
        if OverlayLine.clears(.edit) {
            liveAnswer = nil
            problemDismissed = false
            actBegan = cards.count
        }
        // **THE ATOMS FOLLOW THE SCRIPT TOO.** A replay that rebuilt the
        // scene and left a mutation in the coordinates would be a figure
        // whose script does not account for its own atoms.
        defer { applyMutations() }
        var fresh = JournalledScene()
        for card in script.cards where card.enabled {
            // The card holds the parsed statement, so replay never re-parses
            // and cannot drift from what the card displays.
            fresh.apply(card.statement)
        }
        scene = fresh
        // **AND EVERYTHING ELSE THE SCRIPT PRODUCES.**
        //
        // A rebuild replayed the SCENE and left four pieces of derived
        // state exactly as they were, because each is appended to by its
        // own verb and cleared by nothing:
        //
        //   * `measurements` — undo a `measure` and its dashed line, its
        //     Sheet row and its number stayed, and were still drawn into
        //     an exported figure whose own embedded script no longer
        //     stated the measurement;
        //   * `assertions` — the same, for `annotate`;
        //   * `spinAxis` — undo a `spin` and it kept spinning;
        //   * `alignments` — undo an `align` and it stayed aligned.
        //
        // In each case the app said "Undid …" while the thing was still
        // there, which is R2's plausible wrong answer about the user's own
        // act. Found in fable's end-to-end review, 2026-11-29.
        //
        // Cleared and re-derived from the surviving lines rather than
        // unwound statement by statement: the script IS the state (§1), so
        // what these hold is a function of the script and not a history.
        measurements = []
        assertions = []
        spinAxis = nil
        alignments = [:]
        //
        // **THE CARDS' STATEMENTS, NOT THEIR LINES.** A card holds the
        // parsed statement and its frozen record; `\.line` renders it back
        // to text, and text carries no bindings, so re-deriving from lines
        // recomputed every frozen measurement and annotation a rebuild
        // touched. See the note on `recordMeasurements`.
        let surviving = script.cards.filter(\.enabled).map(\.statement)
        recordMeasurements(surviving)
        recordAssertions(surviving)
        runAlignments(surviving)
        applySpin(surviving)
        contents.scriptStatementCount = scene.scene.statementCount
        // A replay is where lines DISAPPEAR, which is the case the
        // statement log cannot see. See `InteractionTest.liveScript`.
        InteractionTest.liveScript = scene.scene.script
        // **AND THE GROUND THE SCRIPT STATED REACHES THE CANVAS.** One
        // place decides it — `SceneState.ground`, written only by `colour
        // the background in …` — and the viewport reads it here rather than
        // from a `FigureAppearance` built once at startup.
        // One resolver for the phrase, `FigureAppearance.groundColour`,
        // which exists because two of them disagreed about `in light grey`.
        CanvasWorkspace.adoptStatedGround(scene.scene.ground)
        // **AND THE CRASH COPY, because a replay is a script change too.**
        //
        // `writeRecovery` was wired into `submit` alone, and `undo`, `redo`
        // and clicking a card off all return BEFORE it:
        //
        //     case .undo: undoLastStatement(); return
        //
        // So you took a line back, the app died, and the file offered to
        // restore the line you had just removed — the crash copy stale in
        // the one place a user would most mind. Built-but-not-wired, in
        // code written hours earlier, found by asking which paths change
        // the script and checking each against the write rather than
        // trusting the one call site.
        //
        // Here rather than at the three call sites, because this function
        // IS "the script changed, rebuild": anything that edits the script
        // already ends up here, including whatever gets added next.
        writeRecovery()
    }

    /// Resolves an accession against the committed fixtures and opens it.
    ///
    /// Local only: `DATASOURCES.md` requires the app to "open and work fully
    /// with the network off", and anything remote belongs to the audited
    /// `Fetcher` path with its ledger — a view reaching for the network would
    /// be exactly the unclassified egress the connector work spent today
    /// closing.
    /// **The bundle, then the cache, then the network — in that order.**
    ///
    /// `DATASOURCES.md` §1.1: "The app must open and work fully with the
    /// network off, degrading only to what is cached." So a local hit never
    /// touches the network, and this method is unchanged for every structure
    /// that ships inside the app.
    ///
    /// Until now there was no fourth step. `locate` searched the bundle and
    /// the working directory, and `load 4HHB` answered "4HHB not found" while
    /// the identical line in `gawp-cli` fetched it from RCSB — the connectors,
    /// the cache, the ledger and the policy have all existed since Phase 1,
    /// reachable from one of the two binaries.
    /// **A `load` THAT FAILED TAKES ITS LINE BACK OUT OF THE SCRIPT.**
    ///
    /// The card is appended BEFORE the load runs, so the defaults the load
    /// causes sit behind it rather than in front — see the note at the call
    /// site, which is a repair of its own. When the load then failed, the
    /// line stayed: a missing file, an accession no host had, a refused
    /// fetch or air-gap mode left the script asserting `load 2rh1` with
    /// nothing loaded. The margin showed it, ⌘S wrote it, and opening that
    /// file replayed a figure the session never had. §1 makes the script
    /// the state, so a line that did not happen is not state. Fable's A12.
    ///
    /// The REBUILD is the point: a withdrawal that left the journal alone
    /// would be this project's signature defect — the two script sources,
    /// repaired one at a time — and the network path withdraws after the
    /// statement has already reached the journal.
    private func withdrawLoad(_ accession: String) {
        let wanted = accession
            .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            .lowercased()
        guard let card = script.cards.last(where: {
            $0.statement.verb == .load
                && ($0.statement.object?.text ?? "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                    .lowercased() == wanted
        }) else { return }
        do {
            try script.delete(card.id)
        } catch {
            // SAID, NOT SWALLOWED. A delete is refused when a following
            // line's pronoun depends on this one, and then the script
            // genuinely cannot lose the line without changing what the
            // next one means. The reader needs to know which of the two
            // states they are in.
            problem("`\(card.line)` did not load, and its line cannot be "
                    + "removed: \(error)")
            return
        }
        rebuildFromScript()
        note("`\(card.line)` did not load, so its line is not in the script.")
        writeRecovery()
    }

    /// **WHETHER A `load` PUT A STRUCTURE IN THE SESSION**, so the caller
    /// can take the line back out when it did not. See `withdrawLoad`.
    ///
    /// `.fetching` is neither: the answer arrives on another turn of the
    /// loop, and the line stands until it does. Reporting that as failure
    /// would delete every network load the instant it started.
    enum LoadOutcome { case loaded, fetching, failed }

    /// **A MOLECULE TYPED OUT, BUILT HERE RATHER THAN FETCHED.**
    ///
    /// RDKit reads the string, lays it out and embeds it; `SMILES.structure`
    /// writes that as mmCIF and reads it back through the same reader every
    /// other structure comes through, so what lands on the canvas is a
    /// `Structure` with nothing special about it. See `Vendor/rdkit`.
    ///
    /// **THE REFUSAL IS THE REASON RDKIT GAVE**, carried through rather than
    /// replaced. It names the character it stopped at, which is the part a
    /// reader who mistyped a ring closure can act on; "that is not a valid
    /// SMILES" is true of the whole string and tells them nothing.
    @discardableResult
    private func loadSMILES(_ text: String, as given: String?) -> LoadOutcome {
        do {
            let structure = try SMILES.structure(text)
            adopt(structure, named: given ?? text)
            return .loaded
        } catch let refusal as SMILES.Refusal {
            problem("\(refusal.smiles): \(refusal.reason)")
            return .failed
        } catch {
            problem("\(text): it could not be built — \(error)")
            return .failed
        }
    }

    @discardableResult
    private func loadStructure(named accession: String,
                               as given: String? = nil) -> LoadOutcome {
        if let url = Self.locate(accession) {
            return loadStructure(at: url, failing: accession, as: given)
                ? .loaded : .failed
        }
        // SHAPE FIRST, BECAUSE IT COSTS NOTHING. A request for `hello` is
        // refused here with a sentence that says why, rather than becoming a
        // round trip that ends in a 404 someone has to interpret.
        switch Accession.classify(accession) {
        case .failure(let why):
            problem("\(accession): \(why)")
            return .failed
        case .success(let a):
            note("\(a.normalised) is not on this Mac; fetching it.")
            Task { await fetchStructure(a, named: given) }
            return .fetching
        }
    }

    /// Fetches one accession and loads it, or says precisely why not.
    ///
    /// NOTHING SHOWS A SPINNER (§7.1). The structure badge names what is
    /// happening and the card stack gets the outcome, because a fetch is a
    /// thing the user asked for and is entitled to a receipt for — including
    /// which host answered and how many bytes arrived.
    @MainActor
    /// `named` is `load x as NAME`'s chosen name, and it has to travel.
    ///
    /// It did not: the fetch path adopted the structure as the accession,
    /// so after `load 2rh1 as the receptor` fetched from the network, a
    /// later `align the receptor to …` was refused with "the receptor was
    /// never loaded" — while the same script against a cached or bundled
    /// copy worked, because THAT path passes the name. Found in fable's
    /// end-to-end review, 2026-11-29.
    private func fetchStructure(_ accession: Accession,
                                named given: String? = nil) async {
        let (manifest, endpoint) = accession.connector
        let policy = NetworkPolicy(
            airGapped: requests.airGapped,
            // §1.2: an accession is the only class with standing consent. A
            // sequence or a set of coordinates needs asking, every time, and
            // `NetworkPolicy` drops any standing consent for those rather
            // than trusting this call site not to set one.
            standingConsent: [.accession],
            allowedHosts: [manifest.host])
        guard let cache = Self.structureCache() else {
            problem("No cache directory, so nothing can be fetched.")
            return
        }
        let fetcher = Fetcher(cache: cache, ledger: ledger, policy: policy,
                              transport: URLSessionTransport())
        do {
            let data = try await fetcher.fetch(
                manifest, endpointID: endpoint,
                accession: accession.normalised,
                reason: "load \(accession.normalised)")
            let structure = try MMCIFReader().read(data,
                                                   id: accession.normalised)
            adopt(structure, named: given ?? accession.normalised)
            if let r = ledger.all.last {
                note("Fetched \(accession.normalised) from \(manifest.name) "
                     + "· \(data.count) bytes · \(r.decision.rawValue)")
            }
        } catch {
            // THE AIR-GAP REFUSAL IS NOT A FAILURE, and must not read as one.
            if requests.airGapped {
                problem("\(accession.normalised) needs the network, and "
                     + "air-gap mode is on.")
            } else {
                problem("\(accession.normalised) could not be fetched.")
                problem("\(manifest.name) could not supply "
                     + "\(accession.normalised): \(error)")
            }
            // **AND THE LINE GOES.** By the time a fetch fails the statement
            // has reached both script sources and the run that made it has
            // finished, so this is the one path that withdraws after the
            // fact. See `withdrawLoad`.
            withdrawLoad(accession.normalised)
        }
    }

    /// The cache lives in the sandbox container, which is the only writable
    /// place a store build has without asking.
    static func structureCache() -> ContentCache? {
        guard let root = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        return try? ContentCache(
            root: root.appendingPathComponent("gawp-structures"))
    }

    /// Loads a file the USER chose, rather than one `locate` found.
    ///
    /// Split out because every route into the app that is not the `--open`
    /// flag — the open panel, a double-clicked file, a drop on the viewport —
    /// already holds a URL and must not go back through accession lookup,
    /// which searches the bundle and would quietly open a DIFFERENT file of
    /// the same name.
    ///
    /// SECURITY SCOPE is started around the read. A sandboxed app reaches a
    /// user-chosen file only inside that scope, and the entitlement alone is
    /// not enough: without it this reads nothing and reports a corrupt file,
    /// which is the wrong diagnosis for a permissions problem.
    @discardableResult
    private func loadStructure(at url: URL, failing name: String? = nil,
                               as given: String? = nil) -> Bool {
        let label = name ?? url.lastPathComponent
        // **`load "x.dcd"` AND OPENING x.dcd MUST MEAN THE SAME THING.**
        //
        // A statement goes through here and a double-click goes through
        // `open(_:)`, and the trajectory branch lived only in the latter —
        // so a script saying `load "run.dcd"` would have tried to parse a
        // binary trajectory as mmCIF and reported that it could not be
        // read. That is the same divergence adding `.pml` to `open(_:)`
        // already hit tonight, in the same pair of routes.
        if DCDReader.canRead(url) {
            openTrajectory(at: url)
            return true
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let structure = Self.readStructure(at: url) else {
            // **SAY WHAT GAWP READS, not only that this failed.**
            //
            // "x.txt could not be read." tells a user nothing they did not
            // know. The CLI now names the extensions; dropping a file on the
            // app is the likelier way to meet this, so the app should say at
            // least as much.
            // **DO NOT BLAME THE FORMAT FOR A PERMISSION PROBLEM.**
            //
            // This said "could not be read. GAWP reads .cif, .mmcif,
            // .bcif, .pdb, .ent…" — advertising `.pdb` in the act of
            // refusing a `.pdb` file. Caught by opening
            // `fixtures/pdb/1crn.pdb` by path: a sandboxed app has no
            // access to it without a bookmark, so the file never opened
            // and the format was never in question. A reader who believes
            // the message goes off to convert a file that was already fine.
            //
            // The two failures need different answers, so they are told
            // apart before either is given.
            let readable = StructureFile.readableExtensions
                .map { "." + $0 }.joined(separator: ", ")
            if !FileManager.default.isReadableFile(atPath: url.path) {
                problem("\(label) could not be opened. The file is missing, "
                     + "or GAWP has no permission to read it. Opening it "
                     + "from the File menu grants that permission.")
            } else {
                problem("\(label) could not be read. GAWP reads \(readable), "
                     + "and maps as .ccp4, .mrc and .mtz.")
            }
            return false
        }
        // THE NAME THE USER GAVE IT, when they gave one. `load mutant.cif
        // as the mutant` means every later line says `the mutant`, and
        // adopting it as "MUTANT" instead left those lines referring to
        // something the session had never heard of.
        adopt(structure, named: given ?? url.deletingPathExtension()
                                            .lastPathComponent.uppercased())
        return true
    }

    /// Everything that has to happen once a structure exists, from wherever
    /// it came. A second copy of this is how a fetched structure would come
    /// to have no annotation ribbon while a loaded one did.
    /// Says something on the app's own surface, as a card.
    ///
    /// A fetch is a thing the user asked for and is entitled to a receipt
    /// for: which host answered, how many bytes arrived, and whether the
    /// request left the machine at all. §7.1 bans modals and §2 bans panel
    /// furniture, so it goes where everything else the app has to say goes.
    /// **A FAILURE IS A PROBLEM, NOT A NOTE.**
    ///
    /// These went through `note(…)`, which posts a card titled "Data" with
    /// a chip reading `computed · network`. A file that could not be opened
    /// is neither data nor computed, and filing it as both put it in the
    /// same queue as progress messages — where three more cards pushed it
    /// off the screen before anyone read it.
    ///
    /// A problem takes the top of the ladder, holds until the next act, and
    /// is dismissible. It is the only state in which what the reader
    /// believes about the scene is wrong, which is why it outranks
    /// everything including an armed tool.
    /// **WHICH OF THE TWO, DECIDED BY WHETHER THE STATEMENT RAN.**
    ///
    /// A problem is "the only state in which what the reader believes about
    /// the scene is wrong", which is what earns it the top of the ladder and
    /// a dismiss control. So: a statement that DID NOT RUN is a problem —
    /// a refusal, a style sheet that does not exist, a map that is not
    /// loaded, the reason a line did not parse. A statement that ran and did
    /// nothing is an ANSWER: `colour the mutant by chain` set a colour map
    /// and painted no atoms, and the sentence saying so is the reply to
    /// "what did that do?", not a warning.
    ///
    /// Ten call sites moved from `note` to here on 2026-11-26 under that
    /// rule. They had been silent since the status overlay was deleted, so
    /// the choice between the two channels had not mattered for a while.
    /// `head` is the two-word label the line shows above the sentence, and
    /// it is what `CommandLayer` has always put on its own cards. `Not run`
    /// is right for a statement that was refused; a parse failure is `Not
    /// understood`, which is what the card the run produces calls it.
    private func problem(_ line: String, head: String = "Not run") {
        // **ONCE PER SENTENCE.** `use the Nonexistent style` is refused by
        // two guards — the one that records nothing and the one that applies
        // nothing — so the same sentence arrived twice for one statement.
        // The line showed the newest and looked right; `--script` printed it
        // twice, which is how it was seen. The margin's recorder has
        // de-duplicated for the same reason since it was built: the scene
        // applies more than once per statement.
        if case .error(let last)? = cards.last?.body, last == line { return }
        cards.append(CommandLayer.Card(
            title: head, body: .error(line), chips: []))
    }

    /// The card is the RECORD; `liveAnswer` is the SURFACE. Both, because
    /// the record is what `--script` reads and the surface is what a user
    /// reads, and the whole defect this repairs was the two having silently
    /// become different things.
    private func note(_ line: String) {
        cards.append(CommandLayer.Card(
            title: "Data", body: .note(line),
            chips: [CommandLayer.Chip(source: .computed, detail: "network")]))
        liveAnswer = .said(line)
    }

    private func adopt(_ structure: Structure, named name: String) {
        // **THE STRUCTURE'S NAME, AND NOTHING ELSE.**
        //
        // This was also the app's error channel: twelve failures wrote their
        // message here, because it used to be the structure BADGE and the
        // badge was always on screen. The badge went when the context bar
        // took over the identity on 2026-11-22, and the bar shows this only
        // when nothing is SELECTED — so "no style sheet called Glass" and
        // "spin is not applied in the viewport" became invisible the moment
        // a user had something selected, which is most of the time.
        //
        // Found by running one script through both binaries and comparing
        // what each said: the CLI reported eleven things, the app three.
        // Every failure now goes to `note`, which is a card, which is the
        // surface the app already uses for everything else it has to say.
        structureName = name
        // INTO THE SET AS WELL AS THE SLOT. A second `load` used to replace
        // the first outright; both are kept now, and the latest is current.
        structures.add(structure, as: name)
        if !memberOrder.contains(where: { $0.lowercased() == name.lowercased() }) {
            memberOrder.append(name)
        }
        contents.hasStructure = true
        // AN NMR ENSEMBLE IS FRAMES. `INTERFACE.md` §8's Timeline workspace
        // is gated on `frameCount > 1`, and nothing ever set it — so the tab
        // could not appear even for 1D3Z, a committed fixture carrying **ten
        // models** that GAWP has always loaded and always drawn overlaid.
        //
        // I had recorded Timeline as needing a binary `.xtc` reader and a new
        // fixture. That is true of a molecular-dynamics trajectory and false
        // of the data already in the tree: a model is a frame, `show model 3`
        // already parses and resolves to exactly one tenth of 1D3Z's atoms,
        // and the renderer already restricts to it.
        contents.frameCount = Set(structure.atoms.modelNumber).count
        self.structure = structure
        // **THE FILE'S OWN ATOMS, KEPT.** `mutate` is the one verb that
        // changes coordinates, and the structure on screen is then a
        // function of (this file, the `mutate` lines in the script) — see
        // `applyMutations`. Without the original there is nothing for an
        // undo of a mutation to go back to, and the mutation would outlive
        // its own statement: state with no line behind it, which is the one
        // thing §1 forbids.
        self.pristine = structure
        structureRevision += 1
        // **COMPUTED ONCE, READ BY THREE SURFACES.** `marginAnnotations`
        // recomputed `DerivedAnnotations.all` on every draw of the margin,
        // and the viewport overlay needs the same list with the residue
        // indices still on it. Two computations of one fact is how the
        // margin and the figure come to disagree about what is in a
        // structure.
        derivedSites = DerivedAnnotations.all(in: structure)
        // **THE DATABASE PANEL STARTS ASKING.** Reset first, so a second
        // load never shows the previous structure's answers while the new
        // ones are in flight — the panel's own version of the stale-figure
        // defect §1 exists to prevent.
        uniprotState = .pending
        uniprotResult = nil
        uniprotEntry = nil
        siftsMapping = nil
        pfamDomains = []
        klifsEntry = nil
        motifMap = [:]
        siteMap = [:]
        motifAnswers = []
        motifSource = nil
        // The ligand card resets with everything else: a second load must
        // never show the previous structure's ligand while the new one
        // is still being ranked.
        ligandIndex = 0
        ligandFailures = [:]
        paeMatrix = nil
        validation = nil
        matrixFailure = nil
        // The chat clears with the structure: an answer about the last
        // one, left on screen beside a new molecule, is a worse lie than
        // no answer at all.
        chatLog = []
        // **`structureRevision` AS IT IS, not one past it.** It was
        // incremented a few lines above, so `+ 1` made a stamp no load would
        // ever carry: the guard in `fetchUniProtAnnotations` could not pass,
        // every answer was discarded, and the panel sat on `UniProt …` for
        // ever. A guard that cannot pass fails the same way a guard that
        // cannot fire does — silently, and looking exactly like waiting.
        let revision = structureRevision
        Task { await fetchUniProtAnnotations(for: structure, revision: revision) }
        // **THE LIGAND CARD ASKS FROM HERE, not from a view modifier.**
        //
        // The first version hung a `.task(id:)` off the margin, and every
        // fetch came back `cancelled`: a `.task` lives and dies with the
        // identity of the view it is attached to, and this one is rebuilt
        // whenever anything in the shell changes. The card showed
        // "network error: files.rcsb.org: cancelled" for a request that
        // had been made correctly and then killed by SwiftUI.
        //
        // Every other fetch in this file starts here, from the load, for
        // the same reason. All the ranked candidates are asked for at
        // once — a structure has a handful, not hundreds — so stepping
        // through the card's navigation never waits.
        for candidate in LigandChoice.rank(in: structure).prefix(8) {
            let code = candidate.code
            Task { await fetchLigandComponent(code) }
        }
        Task { await fetchMatrix(for: structure, revision: revision) }
        // **A SCREENSHOT CAN ASK A QUESTION.** `--ask "<question>"` runs
        // one through `ask`, the same function the chat box's return key
        // calls, so what it photographs is what a typed question reaches.
        // The alternative — a flag with its own path — photographs
        // something nobody can get to, which is what `--storeshot
        // --script` did for a week.
        // Read from the environment rather than argv: a question is a
        // sentence, and a shell splits a sentence into words before the
        // app ever sees it.
        if let question = ProcessInfo.processInfo.environment["GAWP_ASK"],
           !question.isEmpty {
            Task { @MainActor in
                // Long enough that the database fetches have landed:
                // a screenshot taken before them photographs a refusal
                // about a source that was on its way, which is a picture
                // of the harness rather than of the panel.
                try? await Task.sleep(for: .seconds(12))
                ask(question)
            }
        }
        ribbon = Self.ribbon(for: structure)
        // See `InteractionTest.residueOfAtom`.
        InteractionTest.residueOfAtom = structure.atoms.residueIndex
        InteractionTest.residueNumber = structure.residues.map {
            Int32($0.authSeqID ?? -1)
        }
        InteractionTest.someResidues = Self.someResidues(of: structure)
        InteractionTest.polymerSubject = LoadDefaults.polymerSubject(structure)
        ribbonChain = structure.chains.first?.authAsymID ?? "A"
        applyLoadDefaults(for: structure)
        announceAnnotations(for: structure)
    }

    /// **WHAT THE STRUCTURE SAYS ABOUT ITSELF, SAID OUT LOUD ON LOAD.**
    ///
    /// Marc: "add more onscreen annotations for motifs and annotated
    /// residues automatically when a structure loaded". The markers appear
    /// in the sequence panel's sites row, but a row of glyphs does not tell
    /// you there is anything to look at — so the count goes in the margin,
    /// under the `load` line that produced it, the way a renderer notice
    /// does.
    ///
    /// Nothing found means nothing said. Ubiquitin has no disulphides, no
    /// metals and no ligand, and a line reporting "0 sites" would be noise
    /// claiming to be information.
    /// The derived annotations as margin rows: a name, its criterion, and
    /// the statement a click submits.
    ///
    /// Only those that can say themselves as a sentence the grammar
    /// parses. One that cannot would be a row you can read and cannot
    /// click, and a dead control is worse than an absent one.
    /// **WHAT THE ONE LINE SAYS**, decided by `OverlayLine.resolve` in
    /// `GAWPStyle` rather than here — see that file for the priority ladder
    /// and the invariants a test holds it to.
    ///
    /// Levels 1 to 4 (problem, armed tool, pointer, result) arrive with the
    /// tray; until then they are nil and the line rests on the selection and
    /// the structure, which is exactly what the deleted context bar showed.
    /// The problem the line is showing, until it is dismissed or the next
    /// act clears it. Nil when there is none to show.
    ///
    /// Held rather than derived so `Dismiss` has something to set: the card
    /// itself stays in `cards`, because the card stack is the record and
    /// dismissing is about the LINE.
    private var liveProblem: (head: String, text: String)? {
        guard !problemDismissed else { return nil }

        // The most recent card OF THIS ACT that says something did not
        // happen. A receipt and a renderer note are not problems, and
        // `Applied` is the commonest card there is.
        for card in cards[min(actBegan, cards.count)...].reversed() {
            switch card.body {
            case .error(let t), .refusal(let t), .question(let t):
                return (card.title, t)
            case .effects, .note:
                continue
            }
        }
        return nil
    }

    private var overlayLine: OverlayLine.Line? {
        OverlayLine.resolve(.init(
            problem: liveProblem?.text,
            // **AND WHAT KIND IT IS.** `CommandLayer` labels every card it
            // makes -- `Out of scope`, `Not understood`, `Needs a criterion`
            // -- and the only reader of those labels was `ResultCard`, drawn
            // by nothing since the status overlay went. The line said `Not
            // run` to all of them, which is wrong about a question: that is
            // the app asking for a criterion, not refusing a statement.
            problemHead: liveProblem?.head,
            // **THE ARMED TOOL, which used to be a card.** `.select` is
            // the resting tool and says nothing: a line reading "click a
            // residue" permanently would be the banner a problem is
            // forbidden from becoming.
            tool: toolMode == .select ? nil
                : .init(name: toolMode.rawValue,
                        firstPick: pendingMeasurement),
            // **THE RESULT'S OWN HEAD AND ITS CRITERIA, SPLIT WHERE
            // `frozenRecord` ALREADY JOINS THEM.** §3 decision ② makes the
            // criteria part of the result rather than a tooltip, so the
            // line shows the number large and the criteria beside it rather
            // than dropping them: a count without its cutoffs is the
            // fourth unattributed opinion that decision objects to.
            pointer: pointed,
            // **THE LAST ANSWER, WHICH CLEARS.** This read
            // `measurements.last`, which is permanent state: one measurement
            // and the line showed that number for the rest of the session,
            // outranking every selection made afterwards. `liveAnswer` holds
            // the same split -- the value large, its criteria beside it, as
            // §3 decision ② requires -- and is nil once an act moves past it.
            result: liveAnswer,
            // **THE SHOWN SCENE, NOT THE LIVE ONE**, so a snapshot of a
            // script that selects something shows the verbs beside what it
            // selected. The live scene always wins; this is invisible in
            // the running app, like `shownStructure` and `shownRibbon`.
            selection: shownScene.selected.map {
                .init(phrase: $0, detail: selectionDetail ?? "",
                      resolved: selectionName)
            },
            // **THE SAME SNAPSHOT FALLBACK THE CANVAS USES.** `structureName`
            // is set by the load path, which an `ImageRenderer` pass never
            // runs — so without this the line is absent from every chrome
            // render, which is exactly the surface being reviewed from them.
            structure: shownName.map { name in
                .init(name: name,
                      provenance: shownStructure.map {
                          ContextBar.provenance(
                              $0,
                              simulating: requests.colourVision?.rawValue)
                      } ?? "",
                      siteCount: shownSites.count,
                      hasMap: volumeMap != nil)
            }))
    }

    private var marginAnnotations:
        [(label: String, evidence: String, statement: String)] {
        guard let s = shownStructure else { return [] }
        return shownSites.compactMap { a in
            guard let phrase = a.phrase(in: s) else { return nil }
            return (a.label, a.evidence, "select \(phrase)")
        }
    }

    /// **THE SEARCH FIELD**, under the panel it searches.
    ///
    /// Return submits the result's own statement through `submit`, so a
    /// search result reaches the script as the selection the user could
    /// have typed rather than as "the search result". When the matches
    /// cannot be said as one phrase they are outlined and Return does
    /// nothing: an outline is an observation, a selection is a claim.
    /// The sequence row's colouring, as two words you can click.
    ///
    /// A segmented picker rather than a switch, because the two answers are
    /// not on and off: they are two different questions the row can answer,
    /// and a switch labelled "chemistry" would imply the other state has no
    /// name.
    /// **THE PANEL'S HEADER ROW, INSIDE THE PANEL.**
    ///
    /// This was a right-aligned picker in the stack BELOW `RibbonView`,
    /// which is outside the panel's glass, carrying its own 16 across and 4
    /// down — a padding nothing else in the app used. Fable's review of
    /// 2026-11-28 counted it among the "inconsistent border shapes and
    /// sizes, wasted space, different padding": a control that belongs to
    /// this panel, floating on the canvas under it.
    ///
    /// It is a header now, inside the glass, taking the panel's own inset
    /// like every row it sits above — a titled surface rather than a box
    /// with something stuck to its underside. The title earns its place
    /// twice: the panel had nothing naming it, and a lone segmented control
    /// does not say what it is choosing between.
    ///
    /// The property keeps its name because `SequenceRowColourTests` asks
    /// for it by name, which is the check that there is a control at all
    /// and not only a `--seqcolour` flag.
    ///
    /// STILL CHROME, so it still writes no sentence: the exported figure
    /// and the reloaded session are identical either way, which is the test
    /// §1 applies to everything that is not a statement. Hence the snapshot
    /// guard, and `RibbonView.headerHeight` is added to the panel's frame
    /// under the SAME condition — a reserved 28 pt for a header that is not
    /// drawn would be a band of empty glass across every stored figure.
    @ViewBuilder private var sequenceColouringToggle: some View {
        if !GAWPApp.isRenderingSnapshot {
            HStack(spacing: CGFloat(IconMetrics.gridUnit)) {
                Text("sequence")
                    .font(.system(size: CGFloat(TypeScale.size(.caption)),
                                  weight: .semibold))
                    .foregroundStyle(swiftUIColour(theme.accent))
                Spacer(minLength: 0)
                // **GLASS CHIPS, AND NOT A SEGMENTED PICKER PINNED TO 288
                // POINTS.**
                //
                // Marc, 2026-12-04: *"make the buttons above the ruler
                // glass"* — and the picker had a second problem the store
                // screenshots made plain. It was `.frame(width: gridUnit *
                // 36)`, which is 288 pt for four labels one of which is
                // "Secondary Structure", so at 1440x900 — the size the App
                // Store takes its screenshots at — the last one read
                // "Figure Col" with the rest of the word outside the
                // panel. A control that names the colouring in force, with
                // its name cut in half.
                //
                // Sized by its contents now, so the labels decide the
                // width instead of a number decided before the fourth
                // label existed. The row has about 850 pt to sit in and
                // wants a little over 400.
                HStack(spacing: Chrome.hair) {
                    // **DENSITY, LEFT OF B-FACTOR.** Marc, 2026-12-12:
                    // *"Add a 'Density' button to the left of the
                    // 'B-factor' button which displays the 2mFo-DFc at 1
                    // sigma; make the button toggle to show the
                    // 'Difference' (mFo-Fc) on a second click."*
                    //
                    // **NOT A `SequenceColouring` CASE**, though the row
                    // it sits in is built from that enum. Every case there
                    // answers "what are these residues coloured BY" and
                    // owns a `colour the protein by …` sentence; density
                    // is a thing shown, not a colouring, and forcing it
                    // into the enum would put a `show` verb behind a
                    // property name in `scriptColourMode`'s reverse
                    // lookup — which reads `structureStatement` back by
                    // exact string equality and would then match a
                    // sentence that colours nothing.
                    surfaceChip
                    pocketChip
                    densityChip
                    ForEach(SequenceColouring.allCases, id: \.self) { c in
                        sequenceColourChip(c)
                    }
                }
                .help("What the sequence row's colours mean, and what the "
                      + "figure is put into: the motifs a database assigned, "
                      + "residue chemistry, secondary structure, or the "
                      + "colours the figure is already using.")
            }
        }
    }

    /// **THE POCKET BUTTON — three sentences, one click.**
    ///
    /// Marc, 2026-12-12: *"a 'Pocket' button to the left of the Density
    /// button that zooms in to the ligand (with padding to show
    /// interacting residues) and displays all PLIP interactions with the
    /// ligand … Make the view the same as the current Measure → Hydrogen
    /// bonds menu option."*
    ///
    /// **SENTENCES, NOT A RENDERER MODE.** Each line is one a user could
    /// type, so the script records what the click did and the figure can
    /// be rebuilt, edited or exported from it — §1 allows no state change
    /// without a statement, and a "pocket mode" flag would be exactly
    /// that. It also means the padding is a radius anyone can change by
    /// editing the line rather than a constant buried in the camera.
    ///
    /// **THE RESIDUES THAT BOND, NOT A RADIUS.** Marc, 2026-12-12:
    /// *"interactions should show residues that bond by default."* This
    /// drew `sidechains within 4.5 Å of the ligand`, which is a sphere —
    /// it includes residues that merely pass nearby and, at any radius
    /// small enough to exclude those, starts dropping ones that do bond.
    /// `touching` is GAWP's own van der Waals contact rule, the same one
    /// `measure contacts` reports, so the sticks on screen are the
    /// residues the dashes are drawn to.
    ///
    /// The camera still frames a 5 Å shell rather than the contacting
    /// residues alone: a view fitted exactly to them puts every one
    /// against the edge of the frame, and Marc asked for padding in the
    /// same sentence he asked for the button.
    @ViewBuilder
    private var pocketChip: some View {
        // `LigandChoice.rank` is the app's one answer to "what is the
        // ligand here" — the same ranking `the ligand` resolves through —
        // so the button is enabled exactly when the sentence it writes
        // would find something.
        let has = !(structure.map { LigandChoice.rank(in: $0) } ?? []).isEmpty
        Button {
            submit("show sidechains touching the ligand as sticks")
            submit("look at residues within 5 Å of the ligand")
            submit("measure the interactions between the protein "
                   + "and the ligand")
        } label: {
            Text("Pocket")
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(has ? theme.secondaryText
                                                   : theme.border))
                .padding(.horizontal, Chrome.inner)
                .padding(.vertical, Chrome.hair)
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .disabled(!has)
        .glassSurface(theme, radius: Chrome.wellRadius)
        .overlay(
            RoundedRectangle(cornerRadius: Chrome.wellRadius,
                             style: .continuous)
                .strokeBorder(swiftUIColour(theme.border).opacity(0.4),
                              lineWidth: 1)
        )
        .help(has
              ? "Zoom to the ligand with its contact shell, draw those "
                + "sidechains as sticks, and measure every PLIP "
                + "interaction with it — dashed, with distances."
              : "This structure has no ligand to look at.")
        .accessibilityAddTraits(.isButton)
    }

    /// **THE SURFACE BUTTON — one sentence on, one sentence off.**
    ///
    /// Marc, 2026-12-14: *"add a 'Surface' button to the left of the pocket
    /// button, which shows the surface in the color currently displayed, a
    /// second click hides the surface"*.
    ///
    /// **THE COLOURS COME FREE.** `show the protein as surface` is drawn
    /// over whatever colouring is in force rather than replacing it — the
    /// renderer reports how many it found, and `colour the protein by
    /// chain` on 1BL8 gives "4 colours" on the surface too. So "in the
    /// colour currently displayed" needs no second sentence, and writing
    /// one would overwrite a colouring the user chose.
    ///
    /// **`hide the surface`, not `show … as cartoon`.** The off switch has
    /// to put back whatever the figure was, and only the author knows what
    /// that was; `hide` is the verb the grammar already has for taking a
    /// thing away without claiming anything about what is left.
    ///
    /// Like every chip here it writes sentences, so the script records what
    /// the click did and §1 keeps its rule that no state changes without a
    /// statement behind it.
    /// **THE OFF SWITCH IS A DELETION, NOT A SENTENCE.** Marc, 2026-12-17:
    /// *"The second click of the 'surface' button displays spheres; it should
    /// just hide the surface and revert to how the structure was."*
    ///
    /// It did. A style is keyed by the phrase it applies to, so `show the
    /// protein as surface` overwrote the load default's
    /// `styles["the protein"] = "cartoon"` — the same key — and `hide the
    /// surface` then left that key naming nothing, which the renderer draws
    /// as spheres. The cartoon was removed by the ON click and only became
    /// visible on the OFF one.
    ///
    /// `SurfaceToggle` decides; this runs the answer. Withdrawing the line
    /// and rebuilding replays everything before it, which is precisely "how
    /// the structure was" — and it reaches the journal, ⌘Z and ⌘S, none of
    /// which a scene poked directly would.
    private func toggleSurface() {
        let lines = script.activeStatements.map { $0.render(locale: .enGB) }
        switch SurfaceToggle.next(styles: scene.scene.styles,
                                  lines: lines,
                                  subject: subjectForTools) {
        case .show(let line):
            submit(line)
        case .hide:
            submit(SurfaceToggle.hideSentence)
        case .withdraw(let line):
            withdrawStatement(line)
        }
    }

    /// Removes the last enabled card carrying `line`, then rebuilds.
    ///
    /// The same three steps `withdrawLoad` takes, including the refusal: a
    /// delete is refused when a following line's pronoun depends on this one,
    /// and the reader needs to know which of the two states they are in
    /// rather than watching a button do nothing.
    private func withdrawStatement(_ line: String) {
        guard let card = script.cards.last(where: {
            $0.enabled && $0.line == line
        }) else {
            // The line is in the scene and not in the cards, which is the
            // `--surface` case arriving by another route. Say the sentence
            // instead of failing silently.
            submit(SurfaceToggle.hideSentence)
            return
        }
        do {
            try script.delete(card.id)
        } catch {
            problem("`\(card.line)` cannot be removed: \(error)")
            return
        }
        rebuildFromScript()
        writeRecovery()
    }

    @ViewBuilder
    private var surfaceChip: some View {
        let on = SurfaceToggle.isSurfaced(styles: scene.scene.styles)
        Button {
            toggleSurface()
        } label: {
            Text("Surface")
                .background(GeometryReader { geo in
                    Color.clear
                        .onAppear {
                            InteractionTest.surfaceChipRect =
                                geo.frame(in: .global)
                        }
                        .onChange(of: geo.frame(in: .global)) { _, f in
                            InteractionTest.surfaceChipRect = f
                        }
                })
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: on ? .semibold : .regular))
                .foregroundStyle(swiftUIColour(on ? theme.accent
                                                  : theme.secondaryText))
                .padding(.horizontal, Chrome.inner)
                .padding(.vertical, Chrome.hair)
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .glassSurface(theme, radius: Chrome.wellRadius)
        .overlay(
            RoundedRectangle(cornerRadius: Chrome.wellRadius,
                             style: .continuous)
                .strokeBorder(swiftUIColour(on ? theme.accent : theme.border)
                                .opacity(on ? 0.9 : 0.4),
                              lineWidth: 1)
        )
        .help(on
              ? "Showing the solvent-excluded surface, in the colours the "
                + "figure is already using. Click to put it away."
              : "Draw the solvent-excluded surface over this figure, in "
                + "the colours it is already using.")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    /// **THE DENSITY BUTTON, which is a sentence like every other.**
    ///
    /// One click says `show the map`, a second says `show the difference
    /// map`, a third puts it away — because a button that only ever turns
    /// something on is a button you cannot undo, and `hide` is the verb
    /// the grammar already has for that.
    ///
    /// The label follows what is in force rather than what the next click
    /// will do. A control captioned with its own future tense reads as a
    /// description of the figure and is wrong half the time it is on
    /// screen; this one says what you are looking at.
    @ViewBuilder
    private var densityChip: some View {
        let kind = scene.scene.mapShown ? scene.scene.mapKind : nil
        let on = kind != nil
        let label = kind == .difference ? "Difference" : "Density"
        Button {
            switch kind {
            case nil: submit("show the map")
            case .twoFoFc: submit("show the difference map")
            default: submit("hide the map")
            }
        } label: {
            Text(label)
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: on ? .semibold : .regular))
                .foregroundStyle(swiftUIColour(on ? theme.accent
                                                  : theme.secondaryText))
                .padding(.horizontal, Chrome.inner)
                .padding(.vertical, Chrome.hair)
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .glassSurface(theme, radius: Chrome.wellRadius)
        .overlay(
            RoundedRectangle(cornerRadius: Chrome.wellRadius,
                             style: .continuous)
                .strokeBorder(swiftUIColour(on ? theme.accent : theme.border)
                                .opacity(on ? 0.9 : 0.4),
                              lineWidth: 1)
        )
        .help(kind == nil
              ? "Fetch this entry's deposited 2mFo-DFc map and contour it "
                + "at 1.0 σ, carved 2 Å around the structure."
              : kind == .twoFoFc
              ? "Showing 2mFo-DFc at 1.0 σ. Click for the mFo-DFc "
                + "difference map at 3.0 σ."
              : "Showing the mFo-DFc difference map at 3.0 σ. Click to "
                + "put the density away.")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    /// One chip in the row above the ruler.
    ///
    /// Extracted because four of these inline is where this file's
    /// type-checker budget goes, every time.
    @ViewBuilder
    private func sequenceColourChip(_ c: SequenceColouring) -> some View {
        let on = requests.sequenceColouring == c
        Button {
            // **THE CHOICE IS RECORDED, so a default cannot overwrite it.**
            // `adoptMotifs` moves this row to `motif` when KLIFS answers,
            // and must not do that to somebody who picked one first.
            requests.sequenceColouringChosen = true
            requests.sequenceColouring = c
        } label: {
            Text(c.label)
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: on ? .semibold : .regular))
                .foregroundStyle(swiftUIColour(on ? theme.accent
                                                  : theme.secondaryText))
                .padding(.horizontal, Chrome.inner)
                .padding(.vertical, Chrome.hair)
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .glassSurface(theme, radius: Chrome.wellRadius)
        .overlay(
            RoundedRectangle(cornerRadius: Chrome.wellRadius,
                             style: .continuous)
                .strokeBorder(swiftUIColour(on ? theme.accent : theme.border)
                                .opacity(on ? 0.9 : 0.4),
                              lineWidth: 1)
        )
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var searchField: some View {
        // **NOT IN A SNAPSHOT.** A `TextField` is an `NSViewRepresentable`
        // and cannot be rasterised: it came out as SwiftUI's yellow
        // unsupported-view bar straight across the panel, which is both
        // wrong and the most visible thing in the image. It is chrome
        // besides, so it has no business in an exported figure — the
        // outlines it produces are drawn by `Canvas` and still appear.
        if !GAWPApp.isRenderingSnapshot {
        HStack(spacing: CGFloat(IconMetrics.gridUnit)) {
            // **`find` IS THE PROMPT, NOT A LABEL BESIDE THE BOX.**
            //
            // Marc, 2026-11-26: *"remove 'find' text from outside, include
            // it in the box prefill"*. A word in front of a field is one
            // more thing on a crowded strip, and it stayed on screen after
            // you had started typing, when it had nothing left to say. In
            // the prompt it disappears the moment it is no longer true.
            TextField("find a residue, name or motif", text: $searchQuery)
                .textFieldStyle(.plain)
                // The margin's proportional face, not a terminal's. The
                // reasoning is written out once, over the `ask` field in
                // `CommandBar`; this is the other half of the same pair.
                .font(.system(size: CGFloat(TypeScale.size(.body))))
                .entryLine()
                .focused($searchFocused)
                .onSubmit {
                    // **SELECT, THEN LOOK AT IT.** Marc, 2026-12-11: *"The
                    // find should select and zoom into the part of the
                    // protein that is searched for and also highlight it
                    // in the sequence ruler."* The ruler highlight is the
                    // `outlined` track and has always worked; the zoom
                    // did not exist — Return wrote the selection and left
                    // the camera where it was, so finding a residue on
                    // the far side of the protein showed you nothing.
                    //
                    // Two sentences rather than a camera call, because §1
                    // makes the script the state: `look at the selection`
                    // is a line the author can read, undo and regenerate
                    // the figure from, and a camera moved behind the
                    // script is the silent state change §1 forbids.
                    submitSearch()
                }
            if let r = searchResult, !searchQuery.isEmpty {
                Text(r.summary)
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    // Tabular digits, not a tabular face: the summary is a
                    // count that must not jiggle as it changes, inside a
                    // well whose prompt is set as a sentence.
                    .monospacedDigit()
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
            }
        }
        .entryWell(theme)
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { InteractionTest.findField = geo.frame(in: .global) }
                .onChange(of: geo.frame(in: .global)) { _, f in
                    InteractionTest.findField = f
                }
        })
        }
    }

    /// **WHERE THE SELECTION IS ON SCREEN**, as a fraction of the
    /// viewport, for anchoring the popover beside it.
    ///
    /// Fable's step 3: "a small glass capsule anchored near the selection
    /// with Show as, Colour, Hide and Look at … it puts the verb about
    /// 20 pt from its object." The far-right dropdowns it replaces were
    /// the longest pointer trip in the window.
    ///
    /// Nil when nothing is selected, when the selection resolves to no
    /// atoms, or when its centroid is behind the camera — in which case
    /// the verbs are still on the menu bar and in the context menu, and a
    /// popover parked somewhere confident and wrong would be worse than
    /// none.
    private var selectionAnchor: CGPoint? {
        guard let s = structure, let key = scene.scene.selected,
              let sel = CanvasWorkspace.resolveKey(key, scene.scene, s),
              let e = CanvasWorkspace.Engine.current else { return nil }
        var sum = SIMD3<Float>(repeating: 0)
        var n = 0
        for i in 0..<s.atomCount where sel.contains(i) {
            sum += SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
            n += 1
        }
        guard n > 0 else { return nil }
        let (w, h) = e.host.drawableSize
        guard w > 0, h > 0 else {
            // **A REVIEWER ASKED TO SEE IT.** A snapshot builds a fresh
            // shell with no Metal engine, so the anchor — which needs the
            // live camera and drawable — cannot be computed, and the
            // popover is invisible in every screenshot. That makes the
            // VIEW unreviewable even though the ANCHOR is covered by
            // `ScreenFractionTests` and by `--sitetest`. With
            // `GAWP_SHOW_CHROME` set, fall back to the middle so the
            // control itself can be looked at.
            if ProcessInfo.processInfo
                .environment["GAWP_SHOW_CHROME"] != nil {
                return CGPoint(x: 0.5, y: 0.5)
            }
            return nil
        }
        let centroid = sum / Float(n)
        guard let f = e.camera.screenFraction(of: centroid,
                                              aspect: Float(w) / Float(h))
        else { return nil }
        // Off-screen selections get no popover either: it would sit on an
        // edge pointing at nothing.
        guard f.x > 0, f.x < 1, f.y > 0, f.y < 1 else { return nil }
        return CGPoint(x: CGFloat(f.x), y: CGFloat(f.y))
    }

    /// **EXTRACTED FOR THE TYPE-CHECKER.** Adding the measurements
    /// argument put the whole workspace `switch` over the budget:
    /// "unable to type-check this expression in reasonable time",
    /// reported first against the margin and then against this,
    /// neither of which had grown. A `switch` of views is one
    /// expression to the compiler however it reads to a person.
    @ViewBuilder private var canvasView: some View {
        CanvasWorkspace(structure: shownStructure,
                        structureRevision: structureRevision,
                        sceneState: shownScene,
                        // **THE MEASUREMENTS, TO DRAW.**
                        // Open item 8: these produced a
                        // number and a frozen binding and
                        // nothing in the figure at all.
                        measurements: measurements,
                        assertions: assertions,
                        // **AND ON TO THE FIGURE.** Marc, 2026-11-25:
                        // *"the annotation wiring … I am still not seeing
                        // these on the structure itself"*. He is right, and
                        // the gap is exactly one argument wide: the derived
                        // sites reached the margin and the sites row and
                        // stopped there.
                        sites: derivedSites,
                        siteMarkersVisible: requests.siteMarkersVisible,
                        bottomInset: bottomStrip,
                        trailingInset: requests.marginWidth,
                        spinAxis: spinAxis,
                        structureName: structureName,
                        peers: structures,
                        memberOrder: memberOrder,
                        alignments: alignments,
                        theme: theme,
                        // **NOT CARDS OVER THE FIGURE.**
                        //
                        // Three of these stacked in the top
                        // left of the viewport after every
                        // command — a debug log in the most
                        // valuable part of the window,
                        // named after a subsystem and
                        // written in implementation
                        // vocabulary ("2834 samples, 2
                        // segments"). Fable put it sixth in
                        // its diagnosis and the fix is to
                        // send each kind where it belongs.
                        //
                        // A renderer notice is the
                        // CONSEQUENCE of the statement that
                        // just ran, so it belongs under
                        // that statement, in the margin,
                        // set quieter than the sentence —
                        // where it is still there when you
                        // come back to the figure tomorrow,
                        // which a transient card is not.
                        onRendererNotice: recordNotices,
                        onExportRefused: { line in
                            // **AND IT REACHES A SURFACE.** `cards` is the
                            // record and nothing on screen renders it: the
                            // card stack was drawn inside `StatusOverlay`,
                            // which was deleted on 2026-11-25. So every
                            // word ⌘E had to say — "NOT WRITTEN, nothing is
                            // loaded", "`export as svg` has no container",
                            // "the PDF could not be written", the
                            // legible-type warning — was written to a sink,
                            // and a refused export looked exactly like a
                            // successful one.
                            //
                            // `note(_:)` was repaired for this on 2026-11-27
                            // by also setting `liveAnswer`; this closure was
                            // built the same way and was not. Found in
                            // fable's end-to-end review, 2026-11-29, and it
                            // is the reason every other export defect in
                            // that review could go unnoticed.
                            cards.append(CommandLayer.Card(
                                title: "Export",
                                body: .note(line),
                                chips: [CommandLayer.Chip(
                                    source: .computed,
                                    detail: "export")]))
                            liveAnswer = .said(line)
                        },
                        onStatement: submit,
                        // The camera's own sentence, recorded by the
                        // shell because the shell owns the script. See
                        // `CanvasWorkspace.onCameraSentence`.
                        onCameraSentence: recordCameraSentence,
                        // See `figureResidueColours`: the sequence row's
                        // figure colours are pushed from the canvas, not
                        // read off a static the view does not observe.
                        onOpenResidues: setOpenResidues,
                        onRibbonColours: { c in
                            ribbonColours = c
                            // Every apply lands here, which is where the
                            // row can learn what the figure just became.
                            mirrorRulerToScript()
                            if ProcessInfo.processInfo
                                .environment["GAWP_ARGV_DEBUG"] != nil {
                                let n = "seqpush   \(c.count) colour(s): "
                                    + c.prefix(8).map(String.init)
                                        .joined(separator: ",") + "\n"
                                FileHandle.standardError.write(Data(n.utf8))
                            }
                        },
                        onRibbonScale: { ribbonScale = $0 },
                        onCameraReset: { scene.dropTrailingTurn() },
                        onResetSession: { resetSession() },
                        onSelection: { name, detail in
                            // **THE PHRASE COMES FROM THE SCRIPT,
                            // THE NAME FROM THE STRUCTURE.** A
                            // click writes a `select` statement
                            // (§1 allows no state change without
                            // one), so `scene.scene.selected` is
                            // already the phrase — and the phrase
                            // is `residue 170 of chain E`, which
                            // never says GLU. This carries the
                            // reading beside it. See
                            // `OverlayLine.Selected.resolved`.
                            selectionName = name
                            selectionDetail = detail
                        },
                        tool: toolMode,
                        map: volumeMap,
                        onToolSpent: {
                            toolMode = .select
                            // What the harness reads. See `toolAfterLoop`.
                            InteractionTest.toolAfterLoop = toolMode.rawValue
                        },
                        onMeasurePending: { pendingMeasurement = $0 },
                        onPointed: { p in
                            pointed = p.map { .init(label: $0.label,
                                                    evidence: $0.evidence) }
                        },
                        colourVision: requests.colourVision)
    }

    /// **EXTRACTED FOR THE TYPE-CHECKER, NOT FOR TIDINESS.** Adding one
    /// argument to the canvas put this whole `safeAreaInset` chain over
    /// the budget: "unable to type-check this expression in reasonable
    /// time", reported against the margin, which had not changed. It is
    /// one expression to the compiler however it reads to a person.
    @ViewBuilder private var marginColumn: some View {
        MarginView(
            script: GAWPApp.snapshotScript ?? scene.scene.script,
            theme: theme,
            snapshot: GAWPApp.isRenderingSnapshot,
            notices: rendererNotices,
            // **DERIVED ON EVERY DRAW.** Item 10, option E: never stored,
            // because a stored summary is a second copy of the truth and
            // disagrees the first time something changes without going
            // through it.
            state: MarginState.rows(of: shownScene, in: structure),
            // **THE STATEMENT OPENS THE TAB.** The canvas overlay it
            // used to drive is deleted; this is what keeps `show the
            // ramachandran` meaning something. See `ramachandranAsked`.
            ramachandranAsked: shownScene.ramachandranShown,
            filter: marginFilter,
            subjects: MarginState.subjects(in: shownScene.script),
            onFilter: { marginFilter = $0 },
            onPointed: { p in
                pointed = p.map { .init(label: $0.label,
                                        evidence: $0.evidence) }
            },
            // **A CHIP WRITES THE SENTENCE IT MEANS**, through `submit`,
            // which is the command bar's own funnel. §1 allows no state
            // change without a script line.
            onStatement: { submit($0) },
            onOpen: { openFromPanel($0) },
            // A panel refusal lands where every other consequence does,
            // against the statement that was current when it happened.
            onNotice: { recordNotices($0) },
            annotations: marginAnnotationChips,
            interactions: marginInteractions,
            modelRows: structure.map { ModelDetails.all(of: $0) } ?? [],
            modelSummary: structure.map { ModelDetails.summary(of: $0) } ?? "",
            offline: !FileRequests.shared.networkReachable,
            // **THE SIX-FEATURE PANEL'S DATA.** Marc, 2026-12-02. The
            // header comes with the structure — `MMCIFReader` has set it
            // since Phase 1 — and the contact rows come from the same
            // `marginInteractions` the panel above already draws the
            // counts of, so neither costs a second computation.
            header: structure?.header,
            contacts: marginContacts,
            ligandHalos: marginLigandHalos,
            // The same points the ⌘R overlay draws, already computed and
            // already kept in step with the structure.
            structure: structure,
            ramaPoints: marginRamaPoints,
            // **THE SAME SELECTION THE SEQUENCE RULER DRAWS.**
            // `selectedSpan` already resolves the scene's selection key to
            // residue indices and already distinguishes a real `select`
            // from a styling statement that merely set the key — a
            // distinction that cost half of "selections still not
            // working". Resolving it a second time here is how the plot
            // and the ruler would come to disagree about what is chosen.
            ramaSelected: selectedSpan,
            ramaModels: structure.map {
                Set($0.modelNumbers).count
            } ?? 1,
            // **THE LIGAND CARD.** The ranking is local; the dictionary
            // entry behind the depiction is a fetch, kicked off by the
            // `.task` below rather than from inside `body`.
            ligands: marginLigands,
            ligandIndex: min(ligandIndex, max(0, marginLigands.count - 1)),
            ligandComponent: shownLigandCode.flatMap { ligandEntries[$0] },
            ligandFailure: shownLigandCode.flatMap { ligandFailures[$0] },
            onLigandIndex: { ligandIndex = $0 },
            pae: paeMatrix,
            validation: validation,
            matrixFailure: matrixFailure,
            chat: chatLog,
            onAsk: { ask($0) })
    }

    /// **THE ANNOTATION CHIPS.** The structure's own sources are computed
    /// from the file and are complete offline; the four databases are
    /// pending until their lookups land, and say so rather than showing an
    /// empty panel that cannot be told from a structure with no annotations.
    /// Where the UniProt lookup has got to. `.pending` until the two
    /// requests land; see `fetchUniProtAnnotations`.
    @State private var uniprotState: MarginPanels.SourceState = .pending
    /// The chips it produced, or nil while there are none to show.
    @State private var uniprotResult: [MarginPanels.Chip]?
    /// **THE ENTRY ITSELF, which was being thrown away.**
    ///
    /// `fetchUniProtAnnotations` parsed a `UniProtEntry`, built chips from
    /// its features and dropped the rest — so the function text, the
    /// organism and the gene arrived in every fetch and reached nothing.
    /// The chat tab needs them: *"What is the function of this protein?"*
    /// is one of the four questions Marc listed, and it is the only one
    /// no local computation can answer.
    @State private var uniprotEntry: UniProtEntry?
    /// **THE SIFTS MAPPING THAT CAME WITH IT**, kept for the same reason:
    /// it was a local inside the fetch, so anything needing to place a
    /// UniProt-numbered answer on a residue later had no way to. The
    /// second level of domain needs exactly that — see
    /// `refreshSubdomains`, which can be called long after the fetch that
    /// produced this.
    @State private var siftsMapping: SiftsMapping?
    /// **THE PFAM DOMAINS, which were going the same way.** Marc named
    /// Pfam as one of the chat tab's sources; the app has fetched it
    /// since Phase 2, made chips from the domains and dropped them.
    @State private var pfamDomains: [PfamDomain] = []
    /// **THE KLIFS RECORD, the third going the same way.** Which kinase,
    /// and whether the DFG motif is in or out: the sentence a kinase
    /// person reads before anything else, parsed and thrown away.
    @State private var klifsEntry: KlifsStructure?
    /// **THE MOTIF MAP AND WHO SAID SO**, carried from the fetch to the
    /// structure. A `@State` because the fetch lands long after the load,
    /// and the structure it belongs to is replaced wholesale on the next
    /// one; see the `onChange` that writes it in.
    /// **TWO PLAIN PROPERTIES, NOT AN OPTIONAL TUPLE.** Observing
    /// `motifsFound?.source` put an optional-chained key path into an
    /// already long `.onChange` list and the type checker gave up on the
    /// whole body — the third such surrender in this file today. A
    /// `String?` costs it nothing.
    @State private var motifMap: [Int: String] = [:]
    /// The scattered residues the winning source named: markers and chips,
    /// never stripes. See `MotifRegions`.
    @State private var siteMap: [Int: String] = [:]
    /// **EVERY SOURCE'S ANSWER, BEFORE ONE IS CHOSEN.** Collected during
    /// one fetch and resolved once, by the written-down rule in
    /// `MotifPrecedence`, rather than by the order the chip builders run
    /// in.
    @State private var motifAnswers: [MotifPrecedence.Answer] = []
    @State private var motifSource: String?
    /// The colour statement the load chose for itself. See `adoptMotifs`.
    @State private var defaultColourLine: String?

    private var marginAnnotationChips: [MarginPanels.Chip] {
        guard let s = structure else { return [] }
        return MarginPanels.structureChips(derivedSites, in: s)
            + MarginPanels.pdbChips(s.depositedSites, in: s)
            // **THE SEQUENCE-COMPUTED FAMILIES, which had no row at all.**
            // Empty unless a computed family won, so this never competes
            // with the KLIFS or GPCRdb header; see `computedFamilyChips`.
            + MarginPanels.computedFamilyChips(in: s)
            + uniprotChips
            + MarginPanels.pendingAnnotations(
                besides: ["UniProt", "Pfam", "KLIFS", "GPCRdb"])
    }

    /// **THE UNIPROT CHIPS, or the one chip that says why there are none.**
    ///
    /// Every outcome is a STATE WITH A REASON rather than an empty row.
    /// `.pending` while the two requests are out, and after that one of:
    /// offline, no PDB id to ask SIFTS about, no UniProt mapping for the
    /// chain, or the service's own refusal. A panel that fell silent would
    /// be indistinguishable from a protein UniProt knows nothing about, and
    /// those are different facts.
    private var uniprotChips: [MarginPanels.Chip] {
        if let built = uniprotResult { return built }
        return [MarginPanels.Chip(id: "UniProt", label: "UniProt",
                                  state: uniprotState)]
    }

    /// **ASK SIFTS WHAT THIS CHAIN IS, THEN ASK UNIPROT ABOUT IT.**
    ///
    /// Two accession-keyed requests and nothing else leaves the machine:
    /// §1.2 gives an accession standing consent precisely because it carries
    /// none of the user's own data, and `NetworkPolicy` is built here with
    /// `.accession` alone so a sequence could not be posted even if some
    /// later caller asked it to. The sequence of THIS structure never goes
    /// anywhere — the whole point of going through SIFTS is that a PDB id is
    /// enough to learn what the protein is.
    ///
    /// Runs on load, off the main actor, and writes one piece of state when
    /// it lands. A load that supersedes it is caught by `structureRevision`:
    /// the answer is dropped rather than painted over a different structure,
    /// which is the race a panel like this always has.
    /// **THE DICTIONARY ENTRY THE LIGAND CARD DRAWS FROM.**
    ///
    /// Marc's fifth margin tab wants a 2-D depiction with MW, TPSA and
    /// cLogP under it. None of that can come from the coordinates: a
    /// structure file carries positions and elements and no bond orders
    /// at all, and both published methods are defined over a connection
    /// table with aromaticity on it. `files.rcsb.org/ligands/view/ATP.cif`
    /// is where that lives.
    ///
    /// The egress class is `accession` — a three-character component code
    /// carries nothing of the user's — and `DATASOURCES.md` §1.2 gives
    /// that class standing consent. The `ccd` connector has existed since
    /// Phase 2 and nothing in the app had ever called it.
    ///
    /// **IT SETTLES, ALWAYS.** A request that never returns leaves a card
    /// that reads as "still working" and is indistinguishable from one
    /// that is broken; §7.1 bans the spinner for that reason. Twenty
    /// seconds, then it says so.
    private func fetchLigandComponent(_ code: String) async {
        guard ligandEntries[code] == nil, ligandFailures[code] == nil,
              !ligandAsking.contains(code) else { return }
        ligandAsking.insert(code)
        defer { ligandAsking.remove(code) }

        // **A DICTIONARY ON DISK, BEFORE THE NETWORK.**
        //
        // `GAWP_CCD_DIR` names a directory of component cifs. It exists
        // because the depiction's click could not be checked by the gate
        // at all: the card's data arrives over the `ccd` connector, R7
        // forbids a test that touches the network, and so the one defect
        // this codebase produces most often — code that works and is
        // called from nowhere — was the one thing about a clickable
        // depiction nothing could catch.
        //
        // **IT IS NOT A LOOKALIKE PATH.** The bytes come from a file
        // instead of a host and everything after that is the real route:
        // the same `ChemComponent.read`, the same layout, the same hit
        // test, the same click, the same resolution in the margin. The
        // flag that reads `--storeshot --script` and never calls submit is
        // the mistake this is written against.
        //
        // It is also the shape the ligand panel wants anyway: Marc's
        // pending choice is whether GAWP ships depiction data, and a panel
        // that reads a local dictionary first is a panel that works with
        // no network at all.
        if let dir = ProcessInfo.processInfo.environment["GAWP_CCD_DIR"],
           !dir.isEmpty {
            let file = URL(fileURLWithPath: dir)
                .appendingPathComponent("\(code).cif")
            if let text = try? String(contentsOf: file, encoding: .utf8),
               let component = try? ChemComponent.read(text: text) {
                ligandEntries[code] = component
                return
            }
        }

        guard FileRequests.shared.networkReachable else {
            ligandFailures[code] =
                "offline, and the dictionary entry is not cached"
            return
        }
        let deadline = Task {
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, ligandEntries[code] == nil else { return }
            ligandFailures[code] = "no answer in 20 s"
        }
        defer { deadline.cancel() }

        guard let cache = Self.structureCache() else {
            ligandFailures[code] = "no cache directory"
            return
        }
        // **ONE HOST, DECLARED.** The UniProt fetch beside this listed two
        // hosts and called four, and the two blocks came back as "(not a
        // kinase)" about a kinase — a refusal dressed as a finding. This
        // one asks `files.rcsb.org` and says so.
        let policy = NetworkPolicy(
            airGapped: false, standingConsent: [.accession],
            allowedHosts: [Connectors.ccd.host])
        let fetcher = Fetcher(cache: cache, ledger: ledger, policy: policy,
                              transport: URLSessionTransport())
        do {
            let data = try await fetcher.fetch(
                Connectors.ccd, endpointID: "component", accession: code,
                reason: "ligand card for \(code)")
            let parsed = try await Task.detached { () -> ChemComponent? in
                guard let text = String(data: data, encoding: .utf8) else {
                    return nil
                }
                return try ChemComponent.read(text: text)
            }.value
            guard let component = parsed else {
                ligandFailures[code] =
                    "the dictionary entry could not be read"
                return
            }
            ligandEntries[code] = component
        } catch {
            // The reason, not a shrug: a card that says "failed" sends
            // nobody anywhere.
            ligandFailures[code] = "\(error)"
        }
    }

    /// **THE MATRIX TAB'S DATA, from whichever source this structure has.**
    ///
    /// A predicted model has a PAE matrix beside it at AlphaFold; a
    /// deposited one has a wwPDB validation report with an RSRZ on every
    /// modelled residue. **THE CHOICE IS THE FILE'S, not a guess:**
    /// `ExperimentalMethod.isPredicted` has been read from the coordinates
    /// since Phase 1, and asking the wrong host would produce a 404 that
    /// reads like an absence of data rather than a wrong question.
    // **PARSING RUNS OFF THE MAIN ACTOR, and it did not.**
    //
    // `View` is `@MainActor`, so every method on this struct is too —
    // including the `async` ones. `await fetcher.fetch(...)` suspends and
    // comes back on the main actor, and the `read` that follows it then
    // runs ON THE MAIN THREAD: an XMLParser pass over 162 kB of
    // validation report, a JSON parse of an N x N matrix, a CIF parse per
    // ligand. The UI cannot draw while any of that is happening.
    //
    // **THE INTERACTION HARNESS CAUGHT IT**, which is what it is for:
    // `pointing at a residue names it` failed with "a sequence cell under
    // the pointer named nothing, after two seconds of asking". That check
    // already carries a comment about having been flaky once, and the
    // tempting fix was to raise its timeout again — which would have
    // hidden a real stall behind a guard that cannot fail.
    //
    // Each parse now runs detached. The types are `Sendable` and the
    // inputs are `Data`, so this is the whole change.

    private func fetchMatrix(for s: Structure, revision: Int) async {
        func settle(_ reason: String) {
            guard structureRevision == revision else { return }
            matrixFailure = reason
        }
        guard FileRequests.shared.networkReachable else {
            settle("offline"); return
        }
        guard let cache = Self.structureCache() else {
            settle("no cache directory"); return
        }
        let deadline = Task { [revision] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, structureRevision == revision,
                  paeMatrix == nil, validation == nil else { return }
            matrixFailure = "no answer in 20 s"
        }
        defer { deadline.cancel() }

        let id = s.id.trimmingCharacters(in: .whitespaces)
        if s.method.isPredicted {
            // **THE ACCESSION IS THE UNIPROT ONE, not the file's name.**
            // An AlphaFold model is `AF-P69905-F1-model_v6`, and the PAE
            // file is keyed on P69905. Asking for the whole id gives a
            // 404 that would read as "this model has no PAE".
            guard let accession = Self.uniProtAccession(ofPredicted: id)
            else {
                settle("this model's name does not carry a UniProt "
                       + "accession, so there is nothing to ask for")
                return
            }
            let policy = NetworkPolicy(
                airGapped: false, standingConsent: [.accession],
                allowedHosts: [Connectors.alphafold.host])
            let fetcher = Fetcher(cache: cache, ledger: ledger,
                                  policy: policy,
                                  transport: URLSessionTransport())
            do {
                let data = try await fetcher.fetch(
                    Connectors.alphafold, endpointID: "pae",
                    accession: accession,
                    reason: "PAE matrix for \(accession)")
                let matrix = try await Task.detached {
                    try PredictedAlignedError.read(data)
                }.value
                guard structureRevision == revision else { return }
                paeMatrix = matrix
            } catch {
                settle("\(error)")
            }
        } else {
            guard case .success(let accession) = Accession.classify(id),
                  case .pdb = accession else {
                settle("this file has no PDB id, so there is no "
                       + "validation report to ask for")
                return
            }
            let policy = NetworkPolicy(
                airGapped: false, standingConsent: [.accession],
                allowedHosts: [Connectors.pdbeValidation.host])
            let fetcher = Fetcher(cache: cache, ledger: ledger,
                                  policy: policy,
                                  transport: URLSessionTransport())
            do {
                let data = try await fetcher.fetch(
                    Connectors.pdbeValidation, endpointID: "report",
                    accession: accession.normalised,
                    reason: "validation report for \(accession.normalised)")
                let report = try await Task.detached {
                    try ValidationReport.read(data)
                }.value
                guard structureRevision == revision else { return }
                validation = report
            } catch {
                settle("\(error)")
            }
        }
    }

    /// `AF-P69905-F1-model_v6` -> `P69905`. Nil for anything that is not
    /// an AlphaFold model name, which is the honest answer for a
    /// prediction that came from somewhere else.
    static func uniProtAccession(ofPredicted id: String) -> String? {
        let parts = id.uppercased().split(separator: "-")
        guard parts.count >= 2, parts[0] == "AF" else { return nil }
        let candidate = String(parts[1])
        guard case .success(let accession) = Accession.classify(candidate),
              case .uniProt = accession else { return nil }
        return candidate
    }

    private func fetchUniProtAnnotations(for s: Structure, revision: Int) async {
        func settle(_ state: MarginPanels.SourceState) {
            guard structureRevision == revision else { return }
            uniprotState = state
            uniprotResult = nil
        }
        // **PENDING IS NOT AN ANSWER, AND IT MUST NOT BE A RESTING STATE.**
        //
        // Every failure below settles with a reason, but a request that
        // simply never returns would leave `…` on the chip indefinitely,
        // which reads as "still trying" and is indistinguishable from the
        // bug that was actually here: a stamp the guard could never match.
        // So the wait is bounded and runs out LOUDLY. §7.1 bans the spinner
        // for the same reason — a surface that can only say "working" can
        // never say "failed".
        let deadline = Task { [revision] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, structureRevision == revision,
                  uniprotResult == nil, uniprotState == .pending else { return }
            uniprotState = .absent("(no answer in 20 s)")
        }
        defer { deadline.cancel() }
        // A file off the disk has no accession to ask about. That is not a
        // failure and must not read as one.
        // **A PDB ID, judged by the same classifier `load` uses.** A file
        // off the disk often has no usable id at all, and that is not a
        // failure: SIFTS is keyed by entry, so there is simply nothing to
        // ask. Said as `(no PDB id)` rather than left pending for ever.
        let id = s.id.trimmingCharacters(in: .whitespaces)
        guard case .success(let accession) = Accession.classify(id),
              case .pdb = accession else {
            settle(.absent("(no PDB id)"))
            return
        }
        guard !requests.airGapped else { settle(.offline); return }
        guard FileRequests.shared.networkReachable else {
            settle(.offline); return
        }
        guard let cache = Self.structureCache() else {
            settle(.absent("(no cache directory)")); return
        }
        let policy = NetworkPolicy(
            airGapped: false, standingConsent: [.accession],
            // **EVERY HOST THIS FUNCTION ACTUALLY ASKS.** It listed two and
            // called four: KLIFS and GPCRdb were blocked by the policy, and
            // the blocks were caught and rendered as "(not a kinase)" and
            // "(not a GPCR)" — about 1ATP, which IS a kinase. A refusal
            // dressed as a finding is exactly R2's plausible wrong answer,
            // and it is worse here than a visible failure because a reader
            // has no reason to doubt it.
            allowedHosts: [Connectors.sifts.host, Connectors.uniprot.host,
                           Connectors.pfam.host, Connectors.klifs.host,
                           Connectors.gpcrdb.host])
        let fetcher = Fetcher(cache: cache, ledger: ledger, policy: policy,
                              transport: URLSessionTransport())
        let resolver = EntityResolver(fetcher: fetcher)
        let chain = Set(s.chains.map(\.authAsymID)).sorted().first ?? "A"
        let accession0 = accession.normalised
        do {
            // **SIFTS FIRST, THE FILE SECOND.** See `Structure.fileMapping`.
            //
            // SIFTS wins where both exist: it is the wwPDB's curated
            // mapping, it is maintained after deposition, and it states
            // identity and coverage, none of which is true of the
            // depositor's alignment frozen into the coordinate file.
            //
            // What changed on 2026-12-15 is what happens when SIFTS is NOT
            // there. `_struct_ref_seq` carries the same correspondence for
            // 26 of the 30 committed fixtures — 50 segments, 18 of them
            // with a frame offset — so a 404, a block or a timeout no
            // longer takes the UniProt panel and the Domains button down
            // with it. Before this the whole function ended in `.absent`
            // and the figure lost its domains, for a mapping that was
            // sitting in the file already parsed.
            //
            // The two can name DIFFERENT ENTRIES and both be right: for
            // 1UBQ, SIFTS says P0CG48 (polyubiquitin-C, positions 609–684)
            // and the file says P62988 (ubiquitin, 1–76). Each is internally
            // consistent, so the domains land on the same residues either
            // way; what a reader must not do is mix them, which is why one
            // mapping is chosen here and carried to every source below.
            let mapping: SiftsMapping
            do {
                mapping = try await resolver.sifts(
                    accession.normalised,
                    reason: "annotate \(accession.normalised.uppercased()) "
                          + "chain \(chain)")
            } catch {
                guard let fromFile = s.fileMapping else { throw error }
                note("SIFTS did not answer (\(error)) — using the "
                     + "mapping in the file's own _struct_ref_seq")
                mapping = fromFile
            }
            guard let accession = mapping.accessions(authorChain: chain).first
            else { settle(.absent("(no UniProt mapping)")); return }
            // Kept, not just used and dropped: see `siftsMapping`.
            if structureRevision == revision { siftsMapping = mapping }
            let data = try await fetcher.fetch(
                Connectors.uniprot, endpointID: "entry",
                accession: accession,
                reason: "annotations for \(accession)")
            // 161 kB of JSON with a hundred features: the trimmed
            // fixture this used to be parsed in no time, and the real
            // response does not.
            let entry = try await Task.detached {
                try UniProtFeatures.parse(data)
            }.value
            // Kept, not just mined for chips: see `uniprotEntry`.
            if structureRevision == revision {
                uniprotEntry = entry
                // **AND THE SUB-LEVEL IS RECOMPUTED**, because the
                // membrane topology it may be built from has only just
                // arrived. Door two of the three; see `refreshSubdomains`.
                refreshSubdomains()
            }
            var chips = MarginPanels.uniprotChips(entry, mapping: mapping,
                                                  in: s, authorChain: chain)
            note("UniProt \(entry.accession) · \(entry.name) · "
                 + "\(entry.features.count) features, "
                 + "\(UniProtFeatures.withheld(entry.features)) not shown")

            // **THE OTHER THREE, EACH ON ITS OWN TERMS.** They share the
            // SIFTS mapping already in hand — one request, not four — and
            // each failure is caught separately, because "no Pfam domain"
            // must not take KLIFS down with it.
            // Cleared here as well as on load: a second fetch for the
            // same structure must not add a stale answer to a fresh one.
            //
            // **SEEDED WITH WHAT THE LOAD ALREADY WORKED OUT.** The
            // sequence-computed families are assigned in the reader, so by
            // the time this runs the structure may already carry G boxes or
            // IMGT CDRs. Leaving them out of the answer set did not mean
            // they lost — it meant the first database to answer overwrote
            // them without the rule being consulted, which is precisely the
            // last-writer-wins that `MotifPrecedence` exists to end. In the
            // set they rank after every named source, so `specialist-wins`
            // reads the same whether the answer came over the network or
            // out of the sequence.
            motifAnswers = computedAnswer(in: s).map { [$0] } ?? []
            chips += await pfamChips(accession: accession, mapping: mapping,
                                     fetcher: fetcher, in: s, chain: chain)
            chips += await klifsChips(pdb: accession0, fetcher: fetcher, in: s)
            chips += await gpcrdbChips(entry: entry, accession: accession,
                                       mapping: mapping, fetcher: fetcher,
                                       in: s, chain: chain)

            // **ONE WINNER, CHOSEN BY A WRITTEN RULE, SPLIT ONCE.**
            //
            // Marc, 2026-12-05: `who-wins = specialist-wins` and
            // `what-gets-a-colour = regions-only`. Both live here because
            // this is the only place that has every source's answer at
            // once; deciding either inside a chip builder would be
            // deciding it in a place that cannot see the alternatives.
            //
            // The losing answers are NOT discarded quietly: each source's
            // chips are already in `chips` above, so a reader still sees
            // what CDD said about a kinase. Only the colouring is
            // exclusive, because `Structure.motifs` holds one name per
            // residue and that is what makes the figure and the legend
            // agree.
            if let winner = MotifPrecedence.best(motifAnswers) {
                let split = MotifRegions.split(winner.assignment, in: s)
                motifMap = split.regions
                siteMap = split.sites
                motifSource = winner.source
                // **CALLED, NOT LEFT TO THE OBSERVER.** `.onChange(of:
                // motifSource)` fires only when the NAME changes, so a
                // second fetch that produced a different assignment under
                // the same source — a chain change, a re-resolution —
                // would update the maps and never reach the figure. That
                // is this project's commonest defect: built, and wired on
                // one path only. The call is idempotent; the colour
                // statement below it is guarded against a second submit.
                adoptMotifs()
                // **AND THE STRAYS ARE SAID OUT LOUD.** A residue moved
                // from a stripe to a marker has not been dropped, and the
                // panel has to be able to name it — otherwise the rule
                // reads as the generic source losing six residues.
                chips += MarginPanels.siteChips(split.sites,
                                                source: winner.source, in: s)
            }

            guard structureRevision == revision else { return }
            uniprotState = .ready
            uniprotResult = chips
        } catch {
            // **THE REASON TRAVELS.** "UniProt said no" and "we never asked"
            // are different, and a reader deciding whether to trust an empty
            // panel needs to know which.
            //
            // **AND A 404 IS AN ANSWER, NOT AN ERROR.** SIFTS replies 404
            // for an entry it has no protein mapping for, which is exactly
            // what 1BNA is: a DNA duplex, 24 residues, no polypeptide in
            // it. The panel said `UniProt (HTTP 404 from www.ebi.ac.uk)`,
            // twice, and that is a true sentence that reads as a broken
            // app — it was in the App Store screenshot of the duplex. The
            // GPCRdb path three thousand lines up already does this
            // properly: 404 there says `(not a GPCR)`.
            if let fetch = error as? FetchError,
               case .httpStatus(404, _) = fetch {
                settle(.absent(s.entities.values.contains {
                    $0.polymerKind == .polypeptide
                } ? "(no UniProt mapping)" : "(no protein chains)"))
                return
            }
            settle(.absent("(\(error))"))
        }
    }

    /// **WHAT THE LIGAND IS DOING.** Computed, not fetched: see
    /// `Interactions` for why posting coordinates to a web service is the
    /// one thing this panel must not do.
    ///
    /// **ONCE PER STRUCTURE, NOT ONCE PER DRAW.** This said "derived on
    /// every draw like the rest of the margin, and cheap enough to be — the
    /// grids are built over the ligand's own atoms, not the structure's".
    /// The grids are; `Interactions.profile` also infers bonds and walks
    /// rings over the ENVIRONMENT, which is the whole protein and its
    /// water. Sampled during a held drag of 1ATP on 2026-12-01, 580 of the
    /// main thread's 2020 samples were inside this getter — ring
    /// perception, bond inference and neighbour grids — because the
    /// shell's body is re-evaluated while the figure turns. That is the
    /// 30 fps `BENCHMARKS.md` recorded for a heavy traced figure and left
    /// as "the limit there is not the traced sample alone. Not
    /// investigated further": the GPU had finished in ten milliseconds and
    /// the frame was waiting for an answer that had not changed.
    ///
    /// The answer depends on the atoms and nothing else, so it is kept
    /// against `structureRevision`, which is bumped by a load and by a
    /// mutation and by nothing a drag does.
    /// **THE ROWS THAT WERE ALREADY HERE.**
    ///
    /// `Interactions.Kind` has carried `contacts` since the interactions
    /// panel was built, and that panel draws `kind.count` alone — so every
    /// hydrogen bond's atoms and distance were computed, handed to the
    /// view, and dropped at the point of drawing. This is the same cached
    /// profile, formatted; it costs nothing beyond the formatting.
    /// The Ramachandran points for the margin tab, cached on the
    /// structure's revision like the interaction profile beside it.
    private var marginRamaPoints: [RamachandranPlot.Placed] {
        guard let s = structure else { return [] }
        if interactionCache.ramaRevision == structureRevision {
            return interactionCache.rama
        }
        let placed = RamachandranPlot.place(s)
        interactionCache.rama = placed
        interactionCache.ramaRevision = structureRevision
        return placed
    }

    /// Everything bound, ranked. See `LigandChoice`: the ranking demotes
    /// the crystallisation additives rather than hiding them, because any
    /// of them can be the subject of a structure.
    private var marginLigands: [LigandChoice.Candidate] {
        guard let s = structure else { return [] }
        if interactionCache.ligandRevision == structureRevision {
            return interactionCache.ligands
        }
        let ranked = LigandChoice.rank(in: s)
        interactionCache.ligands = ranked
        interactionCache.ligandRevision = structureRevision
        return ranked
    }

    /// The component code the card is showing, which is what the fetch is
    /// keyed on.
    private var shownLigandCode: String? {
        let ranked = marginLigands
        guard !ranked.isEmpty else { return nil }
        return ranked[min(ligandIndex, ranked.count - 1)].code
    }

    /// **THE ATOMS OF THE SHOWN LIGAND THAT TOUCH THE PROTEIN.**
    ///
    /// Built from `marginInteractions` — the same profile the contacts
    /// table and the interactions panel read — rather than from a second
    /// geometry pass. Two passes would be two answers to one question, and
    /// the halo would eventually disagree with the row directly above it.
    ///
    /// `computeInteractions` puts EVERY non-polymer, non-water atom in the
    /// subject, so for a structure with several ligands this profile covers
    /// all of them at once; `LigandContacts.halos` keeps only the residue
    /// being drawn, which is why it takes the number and the chain.
    private var marginLigandHalos: [LigandContacts.Halo] {
        guard let s = structure else { return [] }
        let ranked = marginLigands
        guard !ranked.isEmpty else { return [] }
        let shown = ranked[min(ligandIndex, ranked.count - 1)]
        return LigandContacts.halos(
            residue: shown.number, chain: shown.chain,
            contacts: marginInteractions.flatMap(\.contacts), in: s)
    }

    private var marginContacts: [ContactTable.Row] {
        guard let s = structure else { return [] }
        return ContactTable.rows(of: marginInteractions, in: s)
    }

    private var marginInteractions: [Interactions.Kind] {
        if interactionCache.revision == structureRevision {
            return interactionCache.kinds
        }
        let kinds = computeInteractions()
        interactionCache.revision = structureRevision
        interactionCache.kinds = kinds
        return kinds
    }

    private func computeInteractions() -> [Interactions.Kind] {
        guard let s = structure else { return [] }
        var ligand = Selection(universe: s.atomCount)
        var environment = Selection(universe: s.atomCount)
        for i in 0..<s.atomCount {
            let r = s.residue(ofAtom: i)
            let polymer = s.entities[r.entityID]?.type == .polymer
            let water = ["HOH", "DOD", "WAT"]
                .contains(r.compID.uppercased())
            // **THE WATERS GO WITH THE ENVIRONMENT**, because a water
            // bridge is a water between the ligand and the protein and a
            // water counted as part of the ligand would bridge to itself.
            if polymer || water { environment.insert(i) }
            else { ligand.insert(i) }
        }
        guard ligand.count > 0 else { return [] }
        return Interactions.profile(s, subject: ligand,
                                    environment: environment)
    }

    /// Opens the panel on a readable window of this chain.
    /// The gutter the label column takes before the cells begin. The
    /// window must be sized to the ROW's width, not the panel's; see
    /// `fitWindow`.
    private var seqGutter: CGFloat { CGFloat(IconMetrics.gridUnit * 11) }

    /// Re-derives the span after the panel's width changes, leaving a span
    /// the user chose alone.
    private func refitWindow(_ width: CGFloat) {
        guard width > 1, !seqWindowZoomed, let w = seqWindow else { return }
        seqWindow = w.refitted(to: max(1, width - seqGutter))
    }

    private func fitWindow(_ r: AnnotationRibbon, _ width: CGFloat) {
        guard width > 1 else { return }
        seqWindowZoomed = false
        // **THE ROW'S WIDTH, NOT THE PANEL'S.** Each row is preceded by a
        // label gutter ("sequence", "B-factor") and a gap, so the cells
        // get less than the panel is measured at. Using the panel's width
        // sized the window 20% too wide and every cell landed just under
        // the six points at which a letter is drawn — a windowed panel
        // showing no more sequence than the unwindowed one, which is the
        // whole feature failing quietly.
        seqWindow = SequenceWindow.initial(
            total: r.columns.count,
            width: max(1, width - seqGutter),
            focus: selectedSpan.min())
    }

    /// What the current query matches in the panel on screen.
    ///
    /// **THE COMPONENTS COME FROM THE FILE, because no rule about the
    /// spelling can tell `ATP` from `DFG`.** Both are three letters and
    /// both are legal one-letter peptides — Ala-Thr-Pro and Asp-Phe-Gly —
    /// and in 1ATP one of them is a bound nucleotide and the other a
    /// kinase motif. `SequenceSearch` offers a component reading and
    /// answers it only when the structure actually holds that component;
    /// without this set it cannot, and the search falls back to the
    /// pattern reading, which says that it is a pattern.
    private var searchResult: SequenceSearch.Result? {
        guard let ribbon, !searchQuery.isEmpty else { return nil }
        return SequenceSearch.run(searchQuery,
                                  columns: ribbon.columns,
                                  chain: ribbonChain,
                                  components: Set(
                                    structure?.components.keys ?? [:].keys))
    }

    /// What Return in the find box does, as ONE function, because the
    /// harness has to be able to run the same thing the key runs.
    ///
    /// **THE `--find` FLAG WAS A LOOKALIKE.** It set `searchQuery`, read
    /// `searchResult`, printed the statement and exited — it never
    /// submitted anything. So every run of it measured the READING and
    /// nothing else, while BUILD.md item 4 asks for three things: *"A hit
    /// must select it, zoom to it, and highlight it in the sequence
    /// ruler — all three, not just the selection."* The select and the
    /// zoom lived in a closure on the TextField that no test could
    /// reach, and the note recording item 4 as done says, accurately,
    /// that `SequenceSearch.readings` was probed. The readings were. The
    /// other two thirds were not, by anything.
    ///
    /// This is the same shape as the `--storeshot --script` flag that
    /// never called `submit`: a harness path that looks like the user's
    /// path, runs beside it, and reports on a journey the user does not
    /// take.
    @discardableResult
    func submitSearch() -> Bool {
        if let line = searchResult?.statement {
            submit(line)
            submit("look at the selection")
            return true
        }
        if searchResult?.askTheModel == true {
            // **A WORD NOTHING HERE COULD READ GOES TO THE MODEL**, which
            // is the path a line nothing understood already takes in the
            // command box. Marc asked for free English in this box; the
            // search owns no model and says when it has run out of
            // readings.
            askTheModel(about: searchQuery)
        }
        return false
    }

    private func leaveFocusMode() {
        focusMode = false
        showScript = focusRestoreScript
        showSequence = focusRestoreSequence
    }

    private func announceAnnotations(for s: Structure) {
        // Spelled out: the reachability guard counts a public type as
        // dead when no other module NAMES it, and the app was using
        // `DerivedAnnotation` through inference alone.
        let all: [DerivedAnnotation] = DerivedAnnotations.all(in: s)
        guard !all.isEmpty else { return }
        var byKind: [DerivedAnnotation.Kind: Int] = [:]
        for a in all { byKind[a.kind, default: 0] += 1 }
        let parts = DerivedAnnotation.Kind.allCases.compactMap { k in
            byKind[k].map { k.counted($0) }
        }
        recordNotices(["sites    " + parts.joined(separator: " · ")])
    }

    /// The opening look, emitted as script lines like any other statement.
    ///
    /// **The app opened every structure as uncoloured spheres.** `load` set
    /// the badge, the ribbon and the viewport and stopped; `Defaults.scriptLines`
    /// — the lines that decide cartoon-or-spheres, by-chain-or-rainbow, and
    /// that print as `default   colour the protein by rainbow` in the CLI —
    /// had exactly one caller, `gawp-cli`'s script runner. So the SAME file
    /// opened two ways gave two different figures, and the one a user actually
    /// double-clicks gave the worse of them: a ball of grey spheres, from the
    /// tool whose argument is that a cartoon coloured by chain is what you
    /// want to see first.
    ///
    /// THROUGH THE COMMAND LAYER, not straight into the scene. §1 allows no
    /// state change without a script line, and these are not an exception to
    /// that rule — they are the reason the rule is survivable, because a
    /// default that writes itself into the script is a default the author can
    /// read, edit, delete and regenerate from. A default applied behind the
    /// script would be precisely the silent state change §1 forbids.
    private func applyLoadDefaults(for s: Structure) {
        // Held until the `load` is in the journal. See `pendingOpeningLook`.
        if deferringOpeningLook {
            pendingOpeningLook = s
            return
        }
        // **A DEFAULT DOES NOT OVERWRITE A STATEMENT THE AUTHOR MADE.**
        //
        // `show the protein as spheres` followed by a load of 1crn rendered
        // a RIBBON: the opening look was written over the earlier line
        // without a word, so the script said spheres and the figure was a
        // cartoon. §1 in the live direction — the script is the state, and
        // here the state disagreed with it.
        //
        // The suppression belongs here rather than in `Defaults.scriptLines`,
        // which is pure and knows nothing about the session. This is the one
        // place that has both: the structure's opening look and the script
        // the author has already written.
        //
        // Keyed on verb + subject, which is what a default would collide
        // with: a `show` of the protein suppresses the style default and
        // leaves the colour default alone, so loading after `show the
        // protein as spheres` still gets its rainbow.
        //
        // (Not written with a backticked ellipsis — `MaterialVocabularyTests`
        // parses every backticked verb-initial line in this file and fills
        // `…` with a NOUN, so a fragment standing for the rest of a
        // predicate fails it. A comment the grammar checks is a comment that
        // cannot drift, which is worth the phrasing.)
        //
        // Found 2026-11-28 while checking that a refusal's own advice was
        // true. V1_4 §6b.
        let look = Defaults.scriptLines(
            chainCount: LoadDefaults.polymerChainCount(s),
            isPredicted: LoadDefaults.looksPredicted(s),
            subject: LoadDefaults.polymerSubject(s),
                    hasSmallMolecules: LoadDefaults.hasSmallMolecules(s),
                    hasMetals: LoadDefaults.hasMetals(s),
            // **THE WHOLE FILE, WHEN THERE IS A FILE.** See
            // `replayStatements`: replaying a script knows what is coming,
            // and a default the file states is the file's line, not a
            // default. Both lists, because a replay can follow statements
            // the session already carried.
            notOverwriting: replayStatements + script.activeStatements)
        // Said out loud, because a default that vanishes without a word is
        // the silent state change §1 forbids, in the other direction.
        for line in look.kept {
            let said = "default   kept `\(line)` out: the script "
                + "already says it\n"
            FileHandle.standardError.write(Data(said.utf8))
        }
        for line in look.emit {
            let echo = CommandLayer.compile(
                line, known: Set(scene.scene.names.keys))
            guard let card = try? CommandLayer.run(
                echo, on: &scene,
                atomsIn: { atomsAffected(by: $0) },
                tallyOf: { tally(of: $0) },
                frozenBinding: { frozenResolution(of: $0) }) else {
                continue
            }
            cards.append(card)
            for l in echo.lines {
                guard let parsed = try? Canon.parse(l) else { continue }
                _ = script.append(parsed)
            }
            // SAID OUT LOUD, exactly as `gawp-cli` says it.
            //
            // Not decoration: it is how `--frametest` can be checked for
            // having applied the defaults at all. The version before this
            // applied them and the only difference visible from outside was
            // the GPU time per frame, which is evidence of something but not
            // of what.
            FileHandle.standardError.write(Data("default   \(line)\n".utf8))
            // **WHICH COLOUR THE LOAD CHOSE FOR ITSELF.**
            //
            // `adoptMotifs` supersedes THIS line and nothing else: a
            // kinase's KLIFS motifs are a better default than `by chain`,
            // but overwriting a `colour the protein by B-factor` that
            // somebody typed two seconds earlier would be worse than
            // having no default at all.
            //
            // The line, not a card id: the first version snapshotted
            // `script.cards` ids right after this function returned, and
            // the cards do not exist yet at that point — so the set was
            // empty, every colour card looked like the user's, and the
            // motif colouring never ran once.
            if line.hasPrefix("colour ") { defaultColourLine = line }
        }
        // **TO THE SCENE, NOT TO THE JOURNAL.**
        //
        // The author's line stays exactly as they wrote it. The CLI does
        // the same — it decorates the statement it applies and never
        // rewrites the `.gawp` file — so a replay re-derives the graft
        // from the same defaults and lands in the same place.
        //
        // Appending a second line instead was the first version, and the
        // journal came out reading `show the protein as surface with
        // shadows` on line 3 and the author's own `show the protein as
        // surface` on line 4, undecorated and last: the figure right and
        // the record wrong, which is the worse of the two.
        //
        // **AND NOT AT SUBMIT TIME EITHER.** The second version amended
        // the line as it was submitted, which never fired once: the
        // opening look is deferred until the load is in the journal, and
        // by then an opened `.gawp` has already run all of its
        // statements. It compiled, it was dead, and only the app's own
        // log said so.
        for (key, add) in look.graft {
            guard let said = (replayStatements + script.activeStatements)
                .first(where: {
                    guard let o = $0.object?.text else { return false }
                    return "\($0.verb.rawValue) \(o.lowercased())" == key
                }) else { continue }
            var line = said.render()
            for name in add { line += " \(name)" }
            let echo = CommandLayer.compile(
                line, known: Set(scene.scene.names.keys))
            guard (try? CommandLayer.run(
                echo, on: &scene,
                atomsIn: { atomsAffected(by: $0) },
                tallyOf: { tally(of: $0) },
                frozenBinding: { frozenResolution(of: $0) })) != nil
            else { continue }
            let kept = add.joined(separator: " ")
            let note = "default   \(kept) kept on `\(said.render())`\n"
            FileHandle.standardError.write(Data(note.utf8))
        }
        contents.scriptStatementCount = scene.scene.statementCount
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
    /// BINARY CIF IS A DIFFERENT READER, and the app never reached it.
    ///
    /// The dispatch itself lives in `GAWPData.StructureFile`, because the app
    /// decides nothing the models already decide — and because a choice made
    /// inside an executable target is a choice no test can import.
    static func readStructure(at url: URL) -> Structure? {
        try? StructureFile.read(contentsOf: url)
    }

    static func locate(_ name: String) -> URL? {
        let fm = FileManager.default
        // An explicit path wins: a user who typed one means it, and silently
        // resolving it as an accession would open a DIFFERENT MOLECULE than
        // the one they named — the worst available failure for this app.
        // EVERY READABLE EXTENSION, not `.cif` and `.gawp` alone -- the
        // same hard-coded pair the open panel and the empty state used to
        // carry, and the reason a dropped `.pdb` path was treated as an
        // accession rather than as the file the user named.
        let named = StructureFile.readableExtensions.contains {
            name.lowercased().hasSuffix(".\($0)")
        }
        if name.contains("/") || named || name.hasSuffix(".gawp") {
            let direct = URL(fileURLWithPath: (name as NSString)
                .expandingTildeInPath)
            if fm.fileExists(atPath: direct.path) { return direct }
        }
        var roots: [URL] = []
        if let res = Bundle.main.resourceURL { roots.append(res) }
        roots.append(URL(fileURLWithPath: fm.currentDirectoryPath))
        let lower = name.lowercased()
        for root in roots {
            // `.gawp` BEFORE `.cif`: the app owns the script format, and a
            // name that matches both should open the script. Nothing in the
            // fixtures is ambiguous today, which is exactly when to decide.
            for sub in ["fixtures", "fixtures/cif", "fixtures/pdb", ""] {
                let script = root.appendingPathComponent(sub)
                    .appendingPathComponent("\(lower).gawp")
                if fm.fileExists(atPath: script.path) { return script }
            }
            // EVERY EXTENSION THE READER HANDLES, not just `.cif`.
            //
            // `StructureFile.read` dispatches `.bcif` to `BinaryCIFReader`,
            // and this looked for `.cif` alone — so a structure shipped only
            // as BinaryCIF could be opened with ⌘O and never found by
            // `load`. It does not bite today because `1ubq` ships as both,
            // which is exactly the kind of coincidence that hides a gap.
            // mmCIF first: where both exist, the text one is the one a user
            // can read beside the figure.
            // **A NAME THAT ALREADY CARRIES ITS EXTENSION.**
            //
            // `load 1ubq.pdb` names a fixture the bundle ships, and this
            // looked for `1ubq.pdb.cif`, `1ubq.pdb.pdb` and so on, found
            // nothing, and fell through to the accession path -- while the
            // statement was journalled as APPLIED, so the app reported
            // `applied load 1ubq.pdb` with nothing loaded and no geometry.
            // The CLI had the identical gap in its own locator.
            if named {
                for sub in ["fixtures/cif", "fixtures/pdb", "fixtures", ""] {
                    let u = root.appendingPathComponent(sub)
                        .appendingPathComponent(lower)
                    if fm.fileExists(atPath: u.path) { return u }
                }
            }
            for sub in ["fixtures/cif", "fixtures/pdb", "fixtures", ""] {
                for ext in StructureFile.readableExtensions {
                    let u = root.appendingPathComponent(sub)
                        .appendingPathComponent("\(lower).\(ext)")
                    if fm.fileExists(atPath: u.path) { return u }
                }
            }
        }
        return nil
    }

    /// The first chain's sequence, as the ribbon's columns.
    static func ribbon(for s: Structure,
                       asserting assertions: [AssertedAnnotation] = [])
        -> AnnotationRibbon? {
        guard let chain = s.chains.first else { return nil }
        // **THE SECONDARY-STRUCTURE TRACK WAS FED `nil` FOR EVERY RESIDUE.**
        //
        // `AnnotationRibbon` has carried a `.secondary` track since §9 was
        // built, `RibbonColumn` has a `secondary` field, and the app passed
        // `nil` into every one of them — so the track existed, drew nothing,
        // and looked like a feature that had not been written. DSSP has been
        // in `GAWPData` the whole time, and `SecondaryStructure.segments` is
        // documented as being "for drawing and for the annotation ribbon".
        //
        // This runs DSSP a second time: the cartoon's build runs it too. That
        // is real work on a large structure and is worth sharing later, but
        // sharing it means threading the scene build's result back out to a
        // function that runs at load, before any scene exists. Correct first.
        let dssp = DSSP.assign(s)
        // One pass over the derived annotations, indexed by residue. The
        // FIRST annotation on a residue wins, in the order
        // `DerivedAnnotations.all` returns — geometry before patterns,
        // because a disulphide is a fact and a pattern match is a
        // resemblance.
        var siteMarks: [Int: (glyph: Character, label: String,
                              selection: String?)] = [:]
        for a in DerivedAnnotations.all(in: s) {
            let g = Character(a.kind.glyph)
            let phrase = a.phrase(in: s)
            // **THE CLAIM ARRIVES WITH ITS BASIS.** "disulphide 3–40"
            // alone is an assertion; with "SG–SG 2.03 Å ≤ 2.5 Å" it is a
            // measurement a reader can disagree with. `measure` made the
            // same choice, and §7's honesty layer is the same idea.
            let said = a.label + " · " + a.evidence
            for r in a.residues where siteMarks[r] == nil {
                siteMarks[r] = (g, said, phrase)
            }
        }
        // B-factor or pLDDT, decided by what the file says it is. The
        // reader sets `.predicted` on positive evidence — the ModelArchive
        // quality categories — so this is the file's own claim, not a
        // guess from a value range.
        let kind: ConfidenceKind = s.method == .predicted ? .pLDDT : .bFactor
        var entries: [ChainSequence.Entry] = []
        for (i, r) in s.residues.enumerated()
        where r.chainIndex == 0 && Aligner.oneLetter(r.compID) != nil {
            entries.append(.init(
                residueIndex: r.isObserved ? i : nil,
                oneLetter: Aligner.oneLetter(r.compID) ?? "X",
                // Unobserved residues are coil by construction in `DSSP`:
                // nothing was modelled, so nothing can be asserted.
                secondary: r.isObserved ? dssp.kind(i).rawValue : nil,
                isObserved: r.isObserved,
                authorNumber: r.authSeqID,
                // The residue's mean B-factor — or its pLDDT, in a
                // predicted model, where the same column means confidence
                // and runs the other way. Nil when nothing was modelled,
                // which is what leaves a gap in the track rather than a
                // zero that would read as "perfectly ordered".
                confidence: CanvasWorkspace.meanB(of: i, in: s),
                // **WHAT THE STRUCTURE SAYS ABOUT ITSELF**, computed on
                // load. Marc: "add more onscreen annotations for motifs and
                // annotated residues automatically when a structure
                // loaded".
                site: siteMarks[i]?.glyph,
                siteLabel: siteMarks[i]?.label,
                siteSelection: siteMarks[i]?.selection))
        }
        guard !entries.isEmpty else { return nil }
        // LATEST ASSERTION WINS where two cover the same residue, which is
        // the same rule the rest of the language uses: a later line is the
        // author changing their mind.
        var asserted: [Int: String] = [:]
        for a in assertions {
            for i in a.residueIndices(in: s) { asserted[i] = a.text }
        }
        return AnnotationRibbon.build(
            ChainSequence(chain: chain.authAsymID, residues: entries),
            asserted: asserted,
            confidenceKind: kind)
    }

    /// COMPILE ONLY. §6: "the compiled canonical script echoed **before
    /// anything runs**."
    ///
    /// This was one `submit()` that compiled and ran together, which removed
    /// the contract §1 is built on — the user is meant to see what their words
    /// became before the scene changes. `CommandLayer` had always separated
    /// `compile` from `run`; the view was what collapsed them.
    /// EVERY ROUTE IN WRITES A SCRIPT LINE. §1 allows no other kind.
    ///
    /// A drop, ⌘O and a Finder double-click all end here, and here they
    /// become `load "<path>"` — the same statement the user could have typed,
    /// submitted through the same command layer. Calling the loader directly
    /// would have been three lines shorter and would have **broken the one
    /// promise the whole program rests on**: that the script reproduces the
    /// figure. A structure opened by a gesture that left no line behind is a
    /// figure whose script does not say where its coordinates came from.
    ///
    /// `AppSurfaceTests` names this invariant beside the load guard, and I
    /// had built all three routes around it before reading the sentence.
    /// **The app declared itself the OWNER of `.gawp` and could not open
    /// one.**
    ///
    /// `Info.plist` lists two document types: `.cif`/`.mmcif`/`.bcif` as
    /// Viewer with rank Alternate, and `.gawp` as **Editor with rank
    /// Owner** — the highest, which makes GAWP the default handler for its
    /// own file format in the Finder. And every opened URL became
    /// `load "<path>"`, so double-clicking a GAWP script handed it to the
    /// structure reader and came back *"x.gawp could not be read"*.
    ///
    /// Claiming a file type is a promise to the operating system. This one
    /// was made in the bundle and broken in the handler, and the only way to
    /// see it was to double-click a script — which no test does and which I
    /// had never done.
    private func open(_ url: URL) {
        defer { requests.toOpen = nil }
        // **A MAP IS A FILE THE APP CAN OPEN NOW.**
        //
        // `MapFile` reads CCP4/MRC directly and turns an MTZ's structure
        // factors into a map through an FFT, and it reports what it did:
        // an MTZ is not a map, it is reflections plus a column pairing plus
        // a grid somebody chose, and a density figure whose provenance is
        // "it appeared" is the kind this project refuses.
        if MapFile.canRead(url) {
            openMap(at: url)
            return
        }
        // **A PyMOL SCRIPT IS OPENED BY TRANSLATING IT.**
        //
        // `gawp-cli convert` has done this since Phase 3 and the app did not
        // link `GAWPMigrate` at all, so the binary with the File menu could
        // not open the format its users have thousands of. The translation
        // is the CLI's, unchanged: a second PyMOL reader would disagree with
        // the first about what a PyMOL "show cartoon, polymer" line means.
        //
        // (Quoted without backticks on purpose. `MaterialVocabularyTests`
        // checks that every backticked statement in this file parses AS
        // GAWP — correctly, because this is the file whose strings the app
        // volunteers to the user. Marking a foreign grammar the same way
        // would make that guard weaker to save me a comment.)
        // **A TRAJECTORY IS APPLIED, NEVER OPENED.** A DCD carries
        // coordinates and an atom count and no topology at all, so it has
        // to attach to a structure already loaded. Refused with that reason
        // when there is none, rather than opening an empty viewer.
        if DCDReader.canRead(url) {
            openTrajectory(at: url)
            return
        }
        // **A FIGURE GAWP MADE IS A SCRIPT GAWP CAN RUN.**
        //
        // Marc, 2026-12-17: *"I load 1atp from the splash screen, then File
        // —> Export, but when I drag the PNG on the canvas, I get an error
        // '….did not load, so its line is not in the script'"*. He was
        // dropping a GAWP figure on GAWP and being told the structure reader
        // could not read it — because every extension that reached the bottom
        // of this function became `load "<path>"`, picture or not.
        //
        // §7 says "the script travels inside the figure" and `writePNG` has
        // put it there since Phase 4; `gawp-cli regenerate` has read it back
        // for just as long. This is the third time a format was readable
        // from the CLI and not from the File menu — `.gawp` and `.pml` are
        // the other two, both repaired above — and this one is the format
        // the provenance block was invented for.
        //
        // BEFORE the `load` fallthrough and after the other readers, which
        // is where the two refusals have to live: a PDF carries the script
        // and nothing reads it, a TIFF never carried one, and both deserve
        // that sentence rather than a structure parser's complaint.
        if FigureReopen.isFigure(url) {
            reopenFigure(at: url)
            return
        }
        if PymolReader.readableExtensions
            .contains(url.pathExtension.lowercased()) {
            openPymolScript(at: url)
            return
        }
        if ChimeraXReader.readableExtensions
            .contains(url.pathExtension.lowercased()) {
            openChimeraXScript(at: url)
            return
        }
        guard url.pathExtension.lowercased() == "gawp" else {
            utterance = "load \"\(url.path)\""
            compile()
            run()
            return
        }
        openScript(at: url)
    }

    /// Runs a `.gawp` file, statement by statement, as if typed.
    ///
    /// THROUGH `Script.parse`, which `gawp-cli run` already uses — §11's
    /// file format has comments, indented continuation lines and frozen
    /// `->` bindings, and a second reader of the same format would be the
    /// duplication this project has paid for all day. The statements are
    /// then submitted one at a time so each becomes a card: §3's panel is
    /// the script, and a file that arrived without passing through the
    /// command layer would be state with no lines behind it.
    /// Opens a density map and rebuilds the scene with it.
    private func openMap(at url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let sharpen = scene.scene.mapSharpenB
            let (map, how) = try MapFile.read(contentsOf: url,
                                              sharpenB: sharpen)
            volumeMap = map
            mapURL = url
            mapSharpenB = sharpen
            note("Map: \(how)")
            // §1: the figure says what it is showing. `show the map` is the
            // statement the rail's map tool already emits, and it now has
            // something to show. Submitting it also rebuilds the scene, so
            // the map cannot sit in the app while the picture carries on
            // without it — this project's commonest defect, in the feature
            // that was most thoroughly missing.
            submit("show the map")
        } catch {
            problem("\(url.lastPathComponent) could not be read as a map: \(error)")
        }
    }

    /// Applies a DCD trajectory's frames to the loaded structure.
    ///
    /// The frames become MODELS, which is what `Structure.modelNumbers`
    /// already documents and what the Timeline workspace is gated on — so
    /// this drives machinery an NMR ensemble already exercises rather than
    /// a second path beside it.
    private func openTrajectory(at url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let current = structure else {
            note("\(url.lastPathComponent) is a trajectory, which carries no "
                 + "topology — no elements, no residue names, no chains. "
                 + "Load the structure it was run on first, then open it "
                 + "again.")
            return
        }
        guard let data = try? Data(contentsOf: url) else {
            problem("\(url.lastPathComponent) could not be read.")
            return
        }
        do {
            let t = try DCDReader.read(data, expecting: current.atomCount)
            let combined = try TrajectoryAttachment.apply(t, to: current)
            let onto = structureName ?? "the structure"
            note("\(url.lastPathComponent): \(t.frames.count) frames of "
                 + "\(t.atomCount) atoms applied to \(onto). "
                 + "The Timeline shows them.")
            adopt(combined, named: structureName ?? url.lastPathComponent)
        } catch {
            // NAMED, with the reason the reader gave. Every structural
            // assumption in that reader throws with a sentence precisely so
            // a file it misunderstands is refused rather than drawn.
            note("\(url.lastPathComponent): \(error)")
        }
    }

    /// Translates a PyMOL script and runs what came out.
    ///
    /// WHAT IT COULD NOT TRANSLATE IS NAMED, not dropped. `PymolReader`
    /// refuses to guess — `BUILD.md` R2 — so a `.pml` usually converts
    /// PARTLY, and a user whose selection quietly vanished would believe the
    /// figure on screen is the figure their script described.
    private func openPymolScript(at url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            problem("\(url.lastPathComponent) could not be read.")
            return
        }
        let result: PymolReader.Result
        do {
            result = try PymolReader().convert(text)
        } catch {
            note("\(url.lastPathComponent) is not a PyMOL script this can "
                 + "translate: \(error)")
            return
        }
        note("\(url.lastPathComponent): \(result.statementCount) statement(s) "
             + "translated from PyMOL.")
        for line in result.skipped {
            // EACH ONE, by name. A count alone tells the user something was
            // lost without telling them what, which is worse than silence
            // because it cannot be acted on.
            note("not translated: \(line)")
        }
        for line in result.script.split(separator: "\n",
                                        omittingEmptySubsequences: true) {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, !t.hasPrefix("#") else { continue }
            utterance = t
            compile()
            run()
        }
    }

    /// Translates a ChimeraX command file and runs what came out.
    ///
    /// The same shape as the PyMOL path, including naming what it could not
    /// translate: ChimeraX's atom specifiers are a language of their own and
    /// a half-right translation selects the wrong atoms silently.
    private func openChimeraXScript(at url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            problem("\(url.lastPathComponent) could not be read.")
            return
        }
        let result: ChimeraXReader.Result
        do { result = try ChimeraXReader().convert(text) } catch {
            note("\(url.lastPathComponent) is not a ChimeraX file this can "
                 + "translate: \(error)")
            return
        }
        note("\(url.lastPathComponent): \(result.statementCount) statement(s) "
             + "translated from ChimeraX.")
        for line in result.skipped {
            note("not translated: \(line)")
        }
        for line in result.script.split(separator: "\n",
                                        omittingEmptySubsequences: true) {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, !t.hasPrefix("#") else { continue }
            utterance = t
            compile()
            run()
        }
    }

    /// **THE RECORDS A SCRIPT ARRIVED WITH**, keyed by the statement line.
    ///
    /// `openScript` re-runs each statement as `statement.render()`, which is
    /// the LINE — without the indented `->` bindings under it. So opening a
    /// published figure's script dropped its frozen records on the floor and
    /// `frozenResolution` then wrote new ones with today's stamp: the record
    /// that says what the figure MEANT, replaced by what the resolver thinks
    /// now. §6 exists to prevent exactly that.
    ///
    /// Consulted by `frozenResolution` before it resolves anything, so the
    /// published record wins. This is §6 for the RECORD, which is not the
    /// same question as whether the frozen atoms are what gets drawn —
    /// `V1_4.md` §9 keeps those apart.
    @State private var replayBindings: [String: FreezeBinding] = [:]

    /// **THE WHOLE FILE IS THE HORIZON WHEN A FILE IS BEING REPLAYED.**
    ///
    /// `Defaults.scriptLines(notOverwriting:)` suppresses an opening-look
    /// line the script already states. The CLI passes the whole script and
    /// says why in `ExecuteScript`: "a batch run can look ahead and an
    /// interactive session cannot, because in a session the later statements
    /// do not exist yet". True of typing, and FALSE of opening a `.gawp`
    /// file — where every statement exists before the first one runs, and
    /// the app was passing only the ones that had already run.
    ///
    /// So a file saying `load 1hho` then `show the protein as cartoon`
    /// replayed as the default cartoon, the default colour, and then the
    /// author's own two lines again: six statements in, eight out, with the
    /// first two belonging to nobody. §1 says a script replays to the same
    /// figure; it should also replay to the same script.
    @State private var replayStatements: [Statement] = []

    /// **THE OPENING LOOK WAITS UNTIL THE `load` IS IN THE JOURNAL.**
    ///
    /// `adopt` applies the defaults, and it is called from inside the load,
    /// which is itself inside `run()` — while the `load` statement has
    /// reached the CARDS (appended before it ran, deliberately) and has NOT
    /// yet reached `scene.scene.script`, which happens at the single
    /// `CommandLayer.run` below. So the journal read
    ///
    ///     show the protein as cartoon
    ///     colour the protein by chain
    ///     load 1hho
    ///
    /// and the margin, which renders the journal, showed a script that
    /// styles a protein before loading one. The cards were fixed for exactly
    /// this in open item 12 and the journal was not: GAWP's two script
    /// sources, repaired one at a time, which is this project's signature
    /// defect.
    @State private var pendingOpeningLook: Structure?
    @State private var deferringOpeningLook = false

    private func openScript(at url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            // SAID AT THE TERMINAL AS WELL AS IN THE BADGE. A sandboxed app
            // reaches only its container and what the user picked, so a path
            // passed on the command line is the case that fails most and the
            // one where a badge nobody is looking at helps least.
            let why = "script    \(url.lastPathComponent) could not be read "
                    + "— a sandboxed app reaches only files you picked or "
                    + "files inside it\n"
            FileHandle.standardError.write(Data(why.utf8))
            problem("\(url.lastPathComponent) could not be read.")
            return
        }
        replayScript(text, named: url.lastPathComponent)
    }

    /// **REBUILDS THE SESSION FROM A FIGURE'S OWN PROVENANCE BLOCK.**
    ///
    /// The four outcomes are each said out loud, because three of them are
    /// the kind of thing a user hits once and gives up on:
    ///
    ///   * a script → replayed through the same path a `.gawp` file takes.
    ///   * no provenance → someone else's PNG, or one of ours from before
    ///     the block existed. Named as such, not as a broken file.
    ///   * a PDF or TIFF → `FigureFormat.reopenRefusal`'s own sentence,
    ///     which says what to export instead.
    ///   * unreadable → the error, carried through rather than replaced.
    ///
    /// NOT `load`. A figure has no coordinates in it; what it has is the
    /// sentences that fetched them, and running those is what reproduces the
    /// session — including the camera, the colouring and the measurements,
    /// none of which a coordinate file carries.
    private func reopenFigure(at url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent
        switch FigureReopen.script(at: url) {
        case .script(let text):
            // SAID OUT LOUD, as every other open path says it: the figure
            // is about to replace the session, and "N statements recovered
            // from the figure" is the CLI's own wording for this.
            let lines = text.components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            let said = "figure    \(name) · \(lines.count) statements "
                     + "recovered from the figure\n"
            FileHandle.standardError.write(Data(said.utf8))
            note("\(name) carries its own script — \(lines.count) "
                 + "statement(s) recovered from the figure.")
            replayScript(text, named: name)
        case .noProvenance:
            note("\(name) carries no GAWP script. Nothing in it says how it "
                 + "was made, so there is nothing to reopen — which is "
                 + "exactly what GAWP's own figures embed a script to "
                 + "prevent.")
        case .cannotRead(let why):
            note("\(name) is \(why)")
        case .unreadable(let why):
            problem("\(name) could not be read: \(why)")
        case .notAFigure:
            // Unreachable: the caller tested `isFigure` first. Stated rather
            // than defaulted, so adding a fifth outcome fails the build here
            // instead of silently doing nothing.
            problem("\(name) is not a figure GAWP can read.")
        }
    }

    /// **RUNS A SCRIPT'S TEXT, STATEMENT BY STATEMENT, AS IF TYPED.**
    ///
    /// Split out of `openScript(at:)` on 2026-12-17 so that a figure dropped
    /// on the canvas replays through the SAME path a `.gawp` file does. The
    /// alternative was a second replayer for the embedded script, and a
    /// replayer written twice is a replayer that will be repaired once —
    /// `FrozenRecords.reResolved` is a PRE-PASS over the whole file and
    /// `replayStatements` is the horizon that stops a default being emitted
    /// ahead of a line the file is about to state. Both are easy to leave out
    /// of a copy, and both are silent when they are missing.
    ///
    /// The NAME is passed rather than the URL because the caller may have no
    /// file: a figure's script comes out of a PNG's `iTXt` chunk, and the
    /// thing to say in the badge is the figure's name, not a path.
    private func replayScript(_ text: String, named name: String) {
        // **THE REASON, NOT JUST THE VERDICT.** `try?` threw away an
        // error that names the word and now names the line too, and left
        // the reader with "is not a valid GAWP script" and nothing to act
        // on. See `GrammarError.onLine`.
        var why = ""
        let attempt: Script?
        do {
            attempt = try Script.parse(text)
        } catch {
            attempt = nil
            let said = (error as? GrammarError)?.description
                ?? error.localizedDescription
            why = " " + said
        }
        guard let parsed = attempt else {
            // LOUD. A script that will not parse is not a structure to fall
            // back on; saying which file and that it is a script is the
            // difference between a bug report and a shrug.
            // **ONE LITERAL, DELIBERATELY.** `AppSurfaceTests` greps
            // this file for "is not a valid GAWP script", so splitting
            // the sentence over two lines failed a check about what the
            // app SAYS by measuring how the source is wrapped. Kept whole
            // rather than fighting it; the test's own weakness is logged.
            let head = "\(name) is not a valid GAWP script."
            note(head + why)
            return
        }
        // SAID OUT LOUD, as `gawp-cli run` says it. Without this the only
        // evidence a script had run at all was the picture, which is no
        // evidence at a terminal and none in CI.
        // THE PRE-PASS, before a single statement runs. A `re-resolve` line
        // sits AFTER the statement it refers to, so gathering these as we go
        // would leave the earlier line's stale binding in the figure.
        reResolved = FrozenRecords.reResolved(in: parsed.statements)
        let note = "script    \(name) · "
                 + "\(parsed.statements.count) statements\n"
        FileHandle.standardError.write(Data(note.utf8))
        // **THE RECORDS FIRST**, before a single statement runs: `run()`
        // asks `frozenResolution`, which must find the script's own binding
        // rather than make a new one.
        replayBindings = [:]
        for statement in parsed.statements {
            if let b = statement.bindings.first {
                replayBindings[statement.render()] = b
            }
        }
        // **AND WHAT THE FILE IS GOING TO SAY**, so a default the file
        // states is not emitted ahead of it. See `replayStatements`.
        replayStatements = parsed.statements
        for statement in parsed.statements {
            utterance = statement.render()
            compile()
            run()
        }
        // Cleared, so a statement TYPED later resolves freshly: the record
        // belongs to the script that arrived, not to the session. The
        // horizon goes with it: once the file has run, the next `load` is
        // an interactive one and cannot see the future again.
        replayBindings = [:]
        replayStatements = []
    }

    /// Runs one statement as if it had been typed.
    ///
    /// The ONLY way anything outside the command bar changes the scene. A
    /// second route would be a second place for §1's invariant to be
    /// forgotten, which is how the viewport click came to light a halo that
    /// no script line accounted for.
    /// **A DRAG'S SENTENCE, RECORDED WITHOUT RE-RUNNING THE SCRIPT.**
    ///
    /// Not through `submit`: that compiles and runs, which for a camera
    /// statement would re-apply the whole script and re-frame the view
    /// mid-gesture, and it APPENDS where this must replace. The statement
    /// still goes through the grammar — it is parsed here and refused if it
    /// does not parse — so there is no second route into the script that
    /// bypasses the language, which is what §1 actually forbids.
    ///
    /// The camera is already where the sentence says; this is the record
    /// catching up with the gesture, not a command being executed.
    private func recordCameraSentence(_ line: String) {
        guard let st = try? Canon.parse(line),
              st.verb == .turn || st.verb == .pan || st.verb == .zoom
        else { return }
        // For `--zoomtest`. `dragSentences` counts the drag's own `turn`
        // and nothing else, so no instrument could see what a gesture
        // other than the drag was costing the script.
        InteractionTest.cameraSentences += 1
        scene.replaceTrailingCamera(st)
        // **AND THE CARDS, WHICH ARE WHAT GETS SAVED.** This line alone
        // was missing, so every orientation reached by mouse was in the
        // margin and in no file: ⌘S wrote `script.text()`, the crash copy
        // wrote `script.activeStatements`, and a rebuild replayed the
        // cards — so a drag survived until the next undo and then the
        // figure snapped back to its default. See
        // `ScriptWorkspace.replaceTrailingCamera`, and
        // `gawp-two-script-sources` for why one of these is always the one
        // that was forgotten.
        script.replaceTrailingCamera(st)
    }

    /// **A LINE TYPED INTO THE CHAT BOX: COMMAND OR QUESTION.**
    ///
    /// Marc, 2026-12-02: the chat answers questions *"and it will also
    /// function like the current command panel for driving the main
    /// structure on the canvas"*. One box, two jobs.
    ///
    /// `ChatRouting` decides, on the grammar's own closed verb list: a
    /// line beginning with one of the 26 verbs is a statement and goes to
    /// `submit`, which is the command bar's own funnel — §1 allows no
    /// state change without a script line, and a line typed into a chat
    /// box is not an exception to that. Everything else is a question for
    /// the fact index.
    ///
    /// **THE INDEX WAS BUILT, TESTED AND REACHABLE FROM NOTHING.** Until
    /// this function existed, `StructureFacts` could be driven only from
    /// `gawp-cli ask`: forty-six facts, twenty tests, and no way for
    /// anyone using the app to ask a single one of them. That is this
    /// project's commonest defect, on the headline feature of the panel.
    private func ask(_ line: String) {
        let verbs = Set(Verb.allCases.map {
            $0.rawValue.lowercased()
                .split(whereSeparator: { !$0.isLetter })
                .first.map(String.init) ?? $0.rawValue.lowercased()
        })
        switch ChatRouting.route(line, verbs: verbs) {
        case .nothing:
            return
        case .command(let statement):
            // Straight to the funnel the command bar uses. The script
            // line it writes IS the record; nothing is added to the chat,
            // because the transcript above already shows it.
            submit(statement)
        case .question(let question):
            chatCounter += 1
            guard let s = structure else {
                chatLog.append(ChatExchange(
                    id: chatCounter, asked: question,
                    answer: "nothing is loaded, so there is nothing to "
                          + "answer about.",
                    source: nil))
                return
            }
            // **WHAT IS STILL IN FLIGHT.** `uniprotState` is the one
            // place that knows, and the chat has to say "still arriving"
            // rather than "not loaded" for a fetch that lands a second
            // later — a reader told a source is missing stops asking.
            var pending: [String] = []
            if uniprotState == .pending {
                if uniprotEntry == nil { pending.append("UniProt") }
                if pfamDomains.isEmpty { pending.append("Pfam") }
            }
            let facts = StructureFacts.build(
                structure: s, header: s.header, uniprot: uniprotEntry,
                pfam: pfamDomains, klifs: klifsEntry, pending: pending)
            if let answer = facts.answer(question) {
                chatLog.append(ChatExchange(
                    id: chatCounter, asked: question,
                    answer: answer.fact.value,
                    source: answer.fact.source.label))
            } else if FactRouter.isAvailable {
                // **THE MODEL IS ASKED ONLY AFTER THE INDEX HAS FAILED**,
                // and it is asked WHICH FACT, never what the answer is.
                // See `FactRouter`: whatever it replies is looked up, so
                // the value and the source that reach the reader are the
                // stored ones. A wrong routing answers a different
                // question correctly, with that answer's own source
                // printed under it — visible. An invented number would
                // not be.
                let id = chatCounter
                // Key and hint: the hint is the fact's own terms, so
                // the model is told what each key means without a second
                // list that could drift from the first.
                let entries = facts.facts.map {
                    (key: $0.key,
                     hint: $0.terms.prefix(4).joined(separator: ", "))
                }
                chatLog.append(ChatExchange(
                    id: id, asked: question,
                    answer: "looking\u{2026}", source: nil))
                Task { @MainActor in
                    let chosen = await FactRouter.key(for: question,
                                                      entries: entries)
                    guard let index = chatLog.firstIndex(where: {
                        $0.id == id
                    }) else { return }
                    if let chosen, let fact = facts.fact(chosen) {
                        chatLog[index] = ChatExchange(
                            id: id, asked: question, answer: fact.value,
                            // **THE READER IS TOLD A MODEL CHOSE.** The
                            // value and its source are the index's, and
                            // which fact was shown was not — so both are
                            // named. A routing that picked the wrong
                            // fact is then something a reader can see
                            // rather than something they must suspect.
                            source: "\(fact.source.label) · chosen by the "
                                  + "on-device model")
                    } else {
                        chatLog[index] = ChatExchange(
                            id: id, asked: question,
                            answer: facts.missing(for: question),
                            source: nil)
                    }
                }
            } else {
                // R2: the refusal in full, naming what the panel does and
                // does not hold. A question that vanished would read as
                // the panel having ignored it.
                chatLog.append(ChatExchange(
                    id: chatCounter, asked: question,
                    answer: facts.missing(for: question),
                    source: nil))
            }
        }
    }

    /// **THE FIGURE TAKES THE MOTIFS WHEN THEY ARRIVE.**
    ///
    /// Marc, 2026-12-03: a kinase should load coloured by its KLIFS
    /// motifs, a GPCR by its GPCRdb segments. The lookup takes a second
    /// or two, so it cannot happen at load — it happens when the answer
    /// lands, which is why an observer calls this.
    ///
    /// The map goes onto the `Structure` rather than into the renderer's
    /// hands, because the renderer already takes a structure and a
    /// property name, which is the road `by chain` and `by secondary
    /// structure` travel. A second channel would be a second way for the
    /// panel and the figure to disagree.
    ///
    /// **NOT IF THE USER HAS ALREADY CHOSEN A COLOUR.** Overwriting a
    /// deliberate `colour the protein by B-factor` with a default two
    /// seconds after it was typed is worse than having no default.
    ///
    /// Extracted from the `onChange` because this file's type checker
    /// gives up on a closure of this size — the third time today.
    /// The load's own assignment as an answer the precedence rule can weigh.
    ///
    /// Nil unless a computed family won at load; see `ComputedFamilies`.
    /// `motifs` and `sites` are rejoined because they are two halves of one
    /// split of one assignment, and the resolver splits again downstream.
    private func computedAnswer(in s: Structure)
        -> MotifPrecedence.Answer? {
        guard let source = s.motifSource,
              ComputedFamilies.isComputed(source) else { return nil }
        let whole = s.assignedMotifs
        guard !whole.isEmpty else { return nil }
        return MotifPrecedence.Answer(source: source, assignment: whole)
    }

    /// **THE RULER MODE THE SCRIPT ITSELF NAMES, if the row has one.**
    ///
    /// `SequenceColouring.structureStatement` already maps a button to the
    /// sentence it writes — Marc, 2026-12-03: *"clicking the 'chemistry'
    /// and 'Figure color' buttons on the ruler should update the structure
    /// color to match"*. This is the same map read backwards, and it is
    /// needed because the relationship was one-way: clicking the button
    /// produced the statement, and the statement did not select the
    /// button, so the window could show a state its own control would
    /// have changed.
    ///
    /// Seen on 1CRN with `colour the protein by secondary structure` in
    /// force, the figure in helix/strand/loop colours, a `Secondary
    /// Structure` button in the row, and `Chemistry` selected.
    ///
    /// **nil FOR A SCHEME THE ROW CANNOT EXPRESS.** `colour the protein by
    /// chain` has no button, and the answer there is to leave the row
    /// alone rather than invent one: `.chemistry` is a deliberate default
    /// — chemistry is information the figure does not carry, and it is
    /// there before any sentence has been written.
    private var scriptColourMode: SequenceColouring? {
        for card in script.cards.reversed()
        where card.statement.verb == .colour {
            let text = card.statement.object?.text ?? ""
            guard text.contains("protein") else { continue }
            return SequenceColouring.allCases.first {
                $0.structureStatement == card.line
            }
        }
        return nil
    }

    /// Moves the row to the scheme the script is actually in. Only while
    /// nobody has picked one, which is the rule `adoptMotifs` follows for
    /// the same reason: a choice made a second earlier is a choice, and
    /// this is a default.
    private func mirrorRulerToScript() {
        guard !requests.sequenceColouringChosen,
              let mode = scriptColourMode,
              requests.sequenceColouring != mode else { return }
        requests.sequenceColouring = mode
    }

    /// **THE DOMAINS, ONTO THE STRUCTURE, THE RULER AND THE FIGURE.**
    ///
    /// The same three places `adoptMotifs` puts a motif assignment, and
    /// for the same reasons. The ribbon was built from the sequence at
    /// load, before the fetch returned, so its columns learn the domains
    /// here; and the figure is re-applied because the structure really
    /// did change — `colour the protein by domain` means something
    /// different once there is an assignment, and without the re-apply a
    /// user who clicked Domains before Pfam answered would be left with
    /// the refusal for ever.
    ///
    /// An empty map is not adopted. "Asked and nothing is here" leaves
    /// `domains` nil, which is what lets the refusal say GAWP has not
    /// asked rather than that the structure has none.
    private func adoptDomains(_ map: [Int: String]) {
        guard !map.isEmpty, var s = structure else { return }
        // **NOTHING HAPPENS WHEN NOTHING CHANGED.** The fetch can land
        // more than once for one model — a reload, a second chain
        // resolving to the same accession — and the first version of this
        // called `rebuildFromScript()` every time it did. That is a full
        // script re-run triggered by a network response arriving, on every
        // structure Pfam has an opinion about, which is nearly all of
        // them. The gate caught it as a hover failure on 1UBQ: the row is
        // asked what is under the pointer while the rebuild is replacing
        // the view that would answer.
        guard s.domains != map else { return }
        s.domains = map
        s.domainSource = "Pfam"
        // **AND THE RULER'S ROW GETS THEM TOO**, so the Domains button has
        // something to colour by. The ribbon was built from the sequence
        // at load, before the fetch returned.
        // **AND THE SECOND LEVEL, if anything can supply one.** It needs
        // the domains that have just landed, so it is computed here rather
        // than where its own inputs arrive — see `refreshSubdomains` for
        // the other two doors into the same room.
        refreshSubdomains(on: &s)
        structure = s
        if let r = ribbon {
            ribbon = r.withDomains(
                map, colours: ColourScheme.domainColours(s),
                subdomains: s.subdomains ?? [:],
                subColours: ColourScheme.subdomainColours(s))
        }
        // **THE SAME RE-APPLY THE MOTIFS USE, AND NOT THE DEFAULT THEY
        // TAKE.** `structureRevision` re-renders a figure that is already
        // asking for domains, so clicking Domains before Pfam answered
        // does not leave it grey for good — the exact defect recorded
        // against `adoptMotifs`.
        //
        // What is deliberately NOT copied is the motif path's "if nobody
        // chose a colour, switch to this one". KLIFS answers for kinases
        // and GPCRdb for receptors, so that default fires on a minority of
        // structures and says something specific when it does. Pfam
        // answers for nearly every protein there is, so the same line
        // would quietly make Domains the colouring of every figure GAWP
        // ever opens — a default nobody asked for, arriving a second after
        // the window did.
        structureRevision += 1
    }

    /// **THE SECOND LEVEL OF DOMAIN, RECOMPUTED FROM WHATEVER HAS
    /// ARRIVED.**
    ///
    /// Marc, 2026-12-12: *"can we give the domains a second level of
    /// detail … lobes, transmembrane, ECD … a finer drill down on the
    /// domain."*
    ///
    /// **THREE DOORS, ONE ROOM.** The inputs land independently and in no
    /// fixed order: Pfam gives the domains, UniProt gives the membrane
    /// topology, KLIFS gives the hinge the lobes are split at. A sub-level
    /// computed when any ONE of them arrives would be right only when that
    /// one happened to be last — the "built but not wired" defect in its
    /// racing form, where the feature works on a fast network and not a
    /// slow one. So all three call this, and this reads whatever is
    /// present.
    ///
    /// **FILTERED TO THE DOMAIN'S OWN RESIDUES.** `Subdomains.topology`
    /// answers for the whole chain, including the tails no Pfam entry
    /// claims. Keeping those would let a membrane band escape the domain
    /// it is supposed to be subdividing, and the first level would stop
    /// being readable. A drill-down on the domain is bounded by it.
    private func refreshSubdomains(on s: inout Structure) {
        guard s.domains != nil else {
            s.subdomains = nil
            s.subdomainOrder = nil
            s.subdomainSource = nil
            return
        }
        guard let a = Subdomains.assign(
                s, features: uniprotEntry?.features ?? [],
                mapping: siftsMapping) else { return }
        let inside = a.labels.filter { s.domains?[$0.key] != nil }
        // **AND STILL MORE THAN ONE PART AFTER THE FILTER.** A domain that
        // turns out to lie entirely on one side of the membrane has a
        // sub-level of one, which is a flat colour wearing a key.
        let kept = Set(inside.values)
        guard kept.count > 1 else { return }
        s.subdomains = inside
        s.subdomainOrder = a.order.filter { kept.contains($0) }
        s.subdomainSource = a.source
    }

    /// The same recompute, for the two callers that already hold the
    /// structure in `self` rather than in hand.
    private func refreshSubdomains() {
        guard var s = structure, s.domains != nil else { return }
        let before = s.subdomains
        refreshSubdomains(on: &s)
        guard s.subdomains != before else { return }
        structure = s
        if let r = ribbon, let map = s.domains {
            ribbon = r.withDomains(
                map, colours: ColourScheme.domainColours(s),
                subdomains: s.subdomains ?? [:],
                subColours: ColourScheme.subdomainColours(s))
        }
        structureRevision += 1
    }

    private func adoptMotifs() {
        guard !motifMap.isEmpty, let source = motifSource,
              var s = structure else { return }
        s.motifs = motifMap
        s.motifSource = source
        // The sites travel with the motifs, from the same answer and the
        // same split, so the panel and the figure cannot disagree about
        // which residue is a segment and which is a contact.
        s.sites = siteMap.isEmpty ? nil : siteMap
        s.sitesSource = siteMap.isEmpty ? nil : source
        structure = s
        // **AND THE RULER'S ROW GETS THEM TOO**, so Marc's Motifs button
        // has something to colour by. The ribbon was built from the
        // sequence at load, before the lookup returned.
        if let r = ribbon {
            ribbon = r.withMotifs(motifMap,
                                  colours: ColourScheme.motifColours(s))
        }
        // **DOOR THREE.** A kinase's lobes are split at the hinge, and the
        // hinge is one of the motifs that has just arrived. Without this
        // the lobes appeared only when KLIFS happened to answer before
        // Pfam did.
        structure = s
        refreshSubdomains()
        s = structure ?? s
        // **THE FIGURE IS RE-APPLIED, because the structure really did
        // change** — it has an assignment now that it did not have a
        // moment ago, and `colour the protein by motif` means something
        // different as a result.
        //
        // Without this, asking for motifs BEFORE the lookup returned left
        // the figure grey for good: the statement was applied against a
        // structure with no motifs, coloured nothing, and the guard below
        // then saw a protein colour already in the script and declined to
        // ask again. Reproduced with `--seqcolour motif`, which requests
        // it at launch; the Motifs button does the same thing to anyone
        // who clicks it inside the first second or two.
        structureRevision += 1
        // A colour the USER chose is left alone; the load's own default
        // is not, because that is what this is a better default than.
        var userColour: String?
        for card in script.cards where card.statement.verb == .colour {
            let line = card.line
            guard line != defaultColourLine else { continue }
            let text = card.statement.object?.text ?? ""
            if text.contains("protein") { userColour = line; break }
        }
        if userColour == nil { submit("colour the protein by motif") }
        // **AND THE ROW ABOVE THE RULER SAYS SO.**
        //
        // The figure went into motif colours with a KLIFS legend beside it
        // while the button row still showed `Chemistry` selected — the
        // initial value, which nothing had moved. Two parts of one window
        // disagreeing about what colouring is in force.
        //
        // **AFTER the early return became a flag, not before.** The first
        // version of this sat below a `return` that fires whenever the
        // script already colours the protein — so it worked for a bare
        // `load 1atp` and did nothing for any script that asks for motifs
        // by name, which is every one of the store's own screenshot
        // scripts. The figure said motif, the row said Chemistry, and the
        // fix had been written one line too late to run.
        //
        // Only while nobody has picked one: a choice made in the second
        // before KLIFS answered is a choice, and this is a default.
        let endsUpByMotif = userColour.map { $0.contains("by motif") } ?? true
        if endsUpByMotif, !requests.sequenceColouringChosen {
            requests.sequenceColouring = .motif
        }
        // **AND THE STRUCTURE TURNS THE RIGHT WAY UP.** Fix 1 and fix 5
        // read the same assignment: the motifs that colour a kinase are
        // the motifs that say where its N-lobe is. The canvas owns the
        // camera, so this is a request rather than a call.
        //
        // **AFTER the submit, not before.** Applying a statement
        // re-applies the script's camera, which restored the view to
        // where the load left it — so re-orienting first left the
        // molecule framed for an orientation it no longer had, hanging
        // off the top of the window. The last word has to be the
        // orientation's.
        requests.reorientRequested = true
    }

    private func submit(_ statement: String) {
        let word = statement.trimmingCharacters(in: .whitespaces).lowercased()
        switch CommandLayer.typedAction(word) {
        case .undo: undoLastStatement(); return
        case .redo: redoLastStatement(); return
        // **THE SEQUENCE PANEL IS CHROME, AND CHROME WRITES NO SENTENCE.**
        //
        // Fable's rule 3, which `ChromeToggleTests` enforces: *would the
        // exported figure, or the session on reload, differ?* It would not,
        // and the test's own comment says what writing one would cost —
        // "that would put `hide script` in a published figure's provenance,
        // which is a claim about the science that is not one."
        //
        // I built it as a STATEMENT first, with an `Entity.sequence` and a
        // scene flag, and that test is what caught it. So it is an action
        // the command bar answers before the parser, beside `undo` and
        // `zoom in`: the sentence works, the panel opens, the script stays
        // about the molecule, and the toggle keeps deciding on its own.
        case .sequence(let shown):
            if focusMode, shown { leaveFocusMode() }
            showSequence = shown
            note(shown
                 ? "The sequence panel is open. It is part of the window "
                     + "rather than part of the figure, so no line is "
                     + "written and an exported figure is the same either way."
                 : "The sequence panel is closed.")
            return
        case .pan, .none: break
        }
        // **`pan left` BECOMES THE ABSOLUTE SENTENCE A DRAG WRITES.**
        //
        // Resolved here rather than in `CommandLayer.compile` — where `zoom
        // in` is — because a pan needs the camera's whole basis and not one
        // number, and the renderer is holding it. The arithmetic itself is
        // in `CommandLayer.relativePan`, so it is tested without a camera.
        //
        // It goes back through `submit`, so the rewritten statement takes
        // exactly the path a typed `pan the view to 1 2 3` takes: into the
        // script, the margin and the cards, with `applyCamera` moving the
        // camera to it afterwards.
        if let f = FrameCounter.shared.cameraTarget,
           let r = FrameCounter.shared.cameraRight,
           let u = FrameCounter.shared.cameraUp,
           let h = FrameCounter.shared.cameraHalfHeight,
           let absolute = CommandLayer.relativePan(word, target: f,
                                                   right: r, up: u,
                                                   halfHeight: h) {
            submit(absolute)
            return
        }
        // **A NEW STATEMENT CLEARS THE REDO STACK**, which is what every
        // editor does and the only safe rule: a redo applied after the
        // script has moved on would put a line back into a figure it was
        // never part of. See `redoLastStatement`.
        redoStack.removeAll()
        // A statement is an act, and an act clears the problem on the line.
        // `OverlayLine.clears(_:)` is where what counts as an act is
        // decided, so two views cannot disagree about it.
        //
        // **THE RESET ALSO LIVES IN `run()`**, because this one is on
        // `submit` and `submit` is not the only way a statement runs: File
        // ▸ Open, a dropped file, a replayed `.gawp`, a translated PyMOL
        // script and the tool menu all go through `compile(); run()`. So
        // one Dismiss silenced every later problem from all of those —
        // open an unreadable file after dismissing anything and the app
        // said nothing at all. Found in fable's review, 2026-11-29.
        if OverlayLine.clears(.statement) {
            problemDismissed = false
            // BOTH BELONG TO THE ACT THAT RAISED THEM, and this is that
            // act's beginning. The answer is cleared outright; the problem
            // is retired by `liveProblem` reading only from here on, which
            // keeps the record whole — `cards` is what `--script` compares
            // across the two binaries.
            liveAnswer = nil
            actBegan = cards.count
        }
        utterance = statement
        // **WHAT THE APP ACTUALLY DID, for the interaction harness.**
        //
        // A click on a sequence cell or a site marker is only correct if the
        // line it writes names the thing under the pointer, and no check
        // could read that from outside: `--printscript` prints the script
        // after the fact and a screenshot cannot see a sentence. One append
        // on the single funnel every statement passes through gives the
        // harness the one fact it needs, and costs a string in a build that
        // is not running it.
        InteractionTest.statements.append(statement)
        compile()
        run()
        // **AND IF THE SENTENCE ASKED FOR DENSITY, GO AND GET IT.**
        //
        // After `compile()`, because the scene is what knows WHICH map was
        // asked for — reading the statement text here would be a second
        // parser beside the one that just ran.
        fetchMapIfNeeded()
    }

    /// **`show the electron density` NOW FETCHES THE DENSITY.**
    ///
    /// Marc, 2026-12-12: *"'show electron density' currently doesn't work …
    /// Maps will be pulled from common sources such as RCSB if available."*
    /// Until now a map could only arrive through `openMap(at:)` — a file the
    /// user opened by hand — so the sentence answered *"asked for density
    /// and none is open. Open a CCP4, MRC or MTZ file first"*, which is a
    /// true statement and a useless one.
    ///
    /// **PDBe, NOT RCSB, AND FOR A REASON.** RCSB serves structure factors;
    /// turning those into a map needs an FFT that `StructureFactors` says
    /// in its own header it does not have. PDBe serves the finished maps,
    /// both kinds, in the CCP4 format `MapReader` already reads for EMDB,
    /// on a host GAWP already asks. See `Connectors.pdbeMaps`.
    ///
    /// **A MAP THE USER OPENED IS NEVER REPLACED.** Somebody who opens
    /// their own refinement and then clicks Density means the map in front
    /// of them, not the deposited one — so `mapURL` being set stops this.
    private func fetchMapIfNeeded() {
        let wanted = scene.scene.mapKind
        guard scene.scene.mapShown else { return }
        // Already have the right one, or the user brought their own.
        guard mapURL == nil else { return }
        guard volumeMap == nil || fetchedMapKind != wanted else { return }
        guard let id = structureName?.trimmingCharacters(in: .whitespaces),
              id.count == 4, id.allSatisfy(\.isLetter) || true else {
            note("Density comes from the entry's deposited map, so GAWP "
                 + "needs to know which entry this is. Load a PDB entry by "
                 + "its id, or open a CCP4, MRC or MTZ file.")
            return
        }
        guard let cache = Self.structureCache() else { return }
        let kind = wanted
        let endpoint = kind == .difference ? "difference" : "2fofc"
        let fetching = "\(kind.rawValue) map"
        mapFetchInFlight = true
        Task { @MainActor in
            defer { mapFetchInFlight = false }
            let policy = NetworkPolicy(
                airGapped: requests.airGapped,
                standingConsent: [.accession],
                allowedHosts: [Connectors.pdbeMaps.host])
            let fetcher = Fetcher(cache: cache, ledger: ledger,
                                  policy: policy,
                                  transport: URLSessionTransport())
            do {
                let data = try await fetcher.fetch(
                    Connectors.pdbeMaps, endpointID: endpoint,
                    accession: id,
                    reason: "\(fetching) for \(id.uppercased())")
                let v = try await Task.detached {
                    try MapReader().read(data)
                }.value
                volumeMap = v
                fetchedMapKind = kind
                // **AND THE SCRIPT IS REPLAYED, because the picture was
                // already drawn without it.**
                //
                // `show the map` ran a second before these bytes arrived
                // and the scene was built with no map in it. Setting the
                // state is not enough: the scene is built when a statement
                // RUNS, so a map that lands afterwards reaches nothing
                // until something runs again. The first version bumped
                // `structureRevision` and the viewport stayed empty under
                // a status bar reading "2mFo-DFc map for 1ATP from PDBe".
                rebuildFromScript()
                note("\(fetching) for "
                     + "\(id.uppercased()) from PDBe · "
                     + "\(v.columns)×\(v.rows)×\(v.sections) grid, "
                     + "σ \(String(format: "%.3f", v.sigma))")
                structureRevision += 1
            } catch {
                // **NAMED, NOT SWALLOWED.** An entry with no deposited map
                // — every cryo-EM and NMR entry, and the older X-ray ones —
                // is a fact about the entry, and saying nothing would leave
                // a button that looks broken.
                note("No \(fetching) is available for \(id.uppercased()) "
                     + "from PDBe (\(error)). Entries without deposited "
                     + "structure factors have none, and GAWP does not "
                     + "compute one: that needs an FFT it does not have. "
                     + "A CCP4, MRC or MTZ file can be opened instead.")
            }
        }
    }

    /// Verbs the app can act on.
    ///
    /// `show`, `hide`, `colour`, `select`, `label`, `call`, `sharpen` and
    /// `slice` come from `CommandLayer`; `load`, `measure`, `use` and
    /// `lookAt` are handled here.
    static let runnableVerbs: Set<Verb> = [
        .show, .hide, .colour, .select, .label, .call, .sharpen, .slice,
        .load, .measure, .use, .lookAt,
        // `annotate` APPLIES IN THE VIEWPORT and was missing from this list,
        // so the app recorded the assertion, drew it in the ribbon's own
        // lane, and then said "annotate is not applied in the viewport".
        // Denying something it had just done is worse than either answer
        // alone: a user watching the lane appear is told it did not.
        // Added when layer ④ was wired, found by reading the verb list
        // against what the app actually handles.
        .annotate,
        // **`compute` AND `spin`, found by reading the verb list against the
        // app a second time.**
        //
        // `compute the solvent accessible surface` worked in `gawp-cli` and
        // the app could not compute anything at all, though `ShrakeRupley`,
        // `DSSP` and `Ramachandran` all live in `GAWPData`, which the app
        // already links. The dispatch moved to `ComputeDispatch`.
        //
        // `spin` is the opposite case: the CLI refuses it honestly — "a
        // still figure cannot spin" — and that refusal is about a STILL
        // FIGURE. The app has a live camera and `Camera.orbit` has existed
        // since task 2.x. The one binary that can spin was the one that
        // said it could not.
        .compute, .spin,
        // **ALIGN, UNALIGN, COMPARE** — the three verbs that need more than
        // one structure, which the app could not hold until it kept a
        // `StructureSet`. `Aligner`, `Alignment` and `PlacedStructure` have
        // been in `GAWPData` since task 1.11 and `gawp-cli` has composed
        // multi-structure figures for as long.
        .align, .unalign, .compare,
        // `re-resolve` IS the verb §6 gives for updating a frozen binding,
        // and it was listed as unrunnable while the app ignored frozen
        // bindings entirely — so the app refused the remedy for a problem
        // it did not have, and had the problem the remedy exists for.
        .reResolve,
        // **THE CAMERA'S TWO NEW VERBS.** Without them the app would say
        // "`turn` is not applied in the viewport - it runs in a script",
        // which is the exact inversion of the truth: the app is the binary
        // with a live camera, and the sentence exists because a DRAG in
        // this viewport writes it.
        .turn, .save,
        // **AND THE OTHER TWO, which were missed on 2026-11-26 and said
        // exactly that about themselves for two releases.** Measured in the
        // app on 2026-11-27: `pan the view to 1 2 3` panned the camera and
        // reported "`pan` is not applied in the viewport — it runs in a
        // script"; `zoom the view to 48 angstroms` did the same. Four verbs
        // were added to the language that day and two of them to this list.
        .pan, .zoom,
        // `count` ANSWERS in the viewport — that is where the question gets
        // asked. It said "`count` is not applied in the viewport" while
        // printing the answer beside it, on its first end-to-end run.
        .count,
        // **`mutate` IS THE ONE VERB THAT CHANGES COORDINATES**, and the
        // app is where it happens: `applyMutations` re-derives the atoms
        // from the file and the script's own `mutate` lines.
        .mutate,
    ]

    /// SAYS WHEN A STATEMENT PARSED AND CHANGED NOTHING.
    ///
    /// `SceneState.apply` records every line and then switches on the verb,
    /// so a verb it does not handle is recorded and does nothing — in
    /// silence. `INTERFACE.md` §0 lists that as PyMOL tell 7, and the CLI
    /// already refuses to do it: *"not applied — a still figure cannot
    /// spin"*, *"NOT RUN — v1 computes SASA…"*. The app said nothing at all.
    ///
    /// Found `use` and `lookAt` this way, one at a time, and then stopped
    /// patching instances: **this reports the class.** A verb added later
    /// that the app cannot run will announce itself the first time anyone
    /// types it, rather than waiting to be noticed.
    private func reportUnrunVerbs(_ echo: CommandLayer.Echo) {
        for line in echo.lines {
            guard let st = try? Canon.parse(line),
                  !Self.runnableVerbs.contains(st.verb) else { continue }
            // `export` IS NOT UNAPPLIED, it is DEFERRED. The script's
            // export clause chooses the preset and the format that ⌘E will
            // use, so telling the user it "runs in a script" is wrong in a
            // way that matters: they would go looking for another route.
            if st.verb == .export {
                // **AND IT SAYS WHICH FILE ⌘E WILL WRITE.** Since
                // 2026-11-27 a format may name COORDINATES — `export the
                // ligand as pdb` — and "⌘E writes the figure" would send
                // somebody who asked for atoms looking for another route,
                // which is the exact mistake this message was written to
                // prevent for the figure.
                let format = ExportClause.read([line]).format
                note("`export` does not write a file by itself. It sets the "
                     + (FigureFormat.isCoordinates(format)
                        ? "format and what to write; ⌘E writes the "
                          + "coordinates."
                        : "preset and format; ⌘E writes the figure."))
            } else {
                note("`\(st.verb.rawValue)` is not applied in the viewport — "
                     + "it runs in a script.")
            }
            return
        }
    }

    /// Applies a `use the X style` statement.
    ///
    /// **THE APP DID NOT HANDLE `use` AT ALL.** The verb shipped an hour
    /// before this, works in the CLI, and in the app parsed and did nothing —
    /// silently, which `INTERFACE.md` §0 lists as PyMOL tell 7 and which this
    /// session has spent the day finding elsewhere. Found in my own new
    /// feature by asking whether `styles/` reaches the shipped bundle.
    ///
    /// Through `StyleSheetStore` and `StyleSheet.validate`, the same pieces
    /// the CLI uses, so a sheet cannot mean one thing in the app and another
    /// in an export.
    private func applyStyleSheets(_ echo: CommandLayer.Echo) {
        for line in echo.lines {
            guard let st = try? Canon.parse(line), st.verb == .use,
                  let raw = st.object?.text else { continue }
            let wanted = StyleSheetStore.nameOf(raw)
            // The BUNDLE is searched as well as the working directory,
            // because a shipped app's working directory is `/`. LocateTests
            // records the same failure for fixtures: "it loaded nothing
            // unless launched from the project root".
            let found: StyleSheet? = StyleSheetStore.find(
                wanted, bundle: Bundle.main.resourceURL)
            guard let sheet = found,
                  (try? sheet.validate(verbOf: { l in
                      (try? Canon.parse(l))?.verb.rawValue
                  })) != nil
            else {
                problem("No style sheet called \(wanted).")
                continue
            }
            for statement in sheet.statements {
                guard let parsed = try? Canon.parse(statement) else { continue }
                _ = scene.apply(parsed)
                _ = script.append(parsed)
            }
            contents.scriptStatementCount = scene.scene.statementCount
        }
    }

    // MARK: - the session nobody saved

    /// **WHERE THE CRASH COPY LIVES.** Application Support inside the
    /// container: the sandbox lets GAWP write it with no user interaction,
    /// and unlike Caches the system does not purge it.
    ///
    /// `saveSession`'s comment is right that a sandboxed app "has no
    /// writable place of its own" for a session the user is KEEPING — that
    /// one goes through a save panel, into a folder they chose and can find.
    /// This file is for the session they have not saved, and the container
    /// is exactly the right place for it: invisible, which is fine for a
    /// safety net, and not purged, which is the whole requirement.
    private static var recoveryBase: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory,
                                 in: .userDomainMask).first
    }

    /// Called after every statement. Silent by design — see
    /// `SessionRecovery.write`.
    ///
    /// **AN INSTRUMENT RUN IS NOT A SESSION.** The gate launches the app
    /// with `--script`, `--frametest`, `--screenshot` and `--storeshot`
    /// several times a run, and every one of those was leaving a recovery
    /// file behind — so the next person to open GAWP would be told "an
    /// unsaved session from last time is still here" about a session that
    /// was a test. Found by looking in the container after a gate run,
    /// which is the only place it shows.
    ///
    /// A crash during a REAL session is what this is for, and a real
    /// session is one somebody typed into.
    private static let instrumentFlags = [
        "--script", "--frametest", "--screenshot", "--storeshot",
        "--printscript", "--picktest", "--sitetest", "--translate",
        "--dragtest", "--zoomtest", "--passtiming", "--about",
        "--helppage",
    ]

    /// **AND THE HARNESS REDIRECTS IT RATHER THAN LOSING IT.**
    ///
    /// Suppressing the write under `--script` silenced the one instrument
    /// that can watch it happen: the undo path's recovery write is only
    /// observable by running a script that ends in `undo` and reading the
    /// file afterwards. A guard that blocks the test for the behaviour it
    /// guards is the wrong shape.
    ///
    /// So `--recovery-dir <path>` sends the file somewhere the test names,
    /// and the user's container is untouched either way.
    private static var recoveryOverride: URL? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--recovery-dir"),
              i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1], isDirectory: true)
    }

    private func writeRecovery() {
        // The cards, for the reason `saveSession` gives at length. (The
        // journal's load ordering — which is what that reason USED to turn
        // on — was repaired on 2026-11-28: see `pendingOpeningLook`. The
        // cards remain the source because they are what `disable` and
        // `delete` act on, so they are what the session actually is.)
        let lines = script.activeStatements.map { $0.render(locale: .enGB) }
        if let override = Self.recoveryOverride {
            SessionRecovery.write(lines, in: override)
            return
        }
        guard let base = Self.recoveryBase else { return }
        let args = Set(CommandLine.arguments)
        guard !Self.instrumentFlags.contains(where: args.contains) else {
            return
        }
        SessionRecovery.write(lines, in: base)
    }

    /// **FILE ▸ RECOVER LAST SESSION.**
    ///
    /// Opening a script, because §1 means that is what a session IS. The
    /// statements go through `submit` one at a time rather than into the
    /// scene directly, so a recovered session takes the same path a typed
    /// one does and lands in the script, the margin and the cards.
    private func recoverSession() {
        guard let base = Self.recoveryBase,
              let lines = SessionRecovery.read(in: base) else {
            note("There is no unsaved session to recover. GAWP keeps a copy "
                 + "of the script as you type, and removes it when you save "
                 + "with ⌘S.")
            return
        }
        // **NOT OVER A SESSION IN PROGRESS.** Recovering into a window that
        // already has statements would interleave two figures and the script
        // would describe neither.
        guard scene.scene.script.isEmpty else {
            // **NOT "OPEN A NEW WINDOW".** There is no New Window: the
            // item was replaced by Open Structure, and nothing in the app
            // calls `openWindow`. Telling a reader to do something the
            // program cannot do is worse than saying nothing, because they
            // will look for it. Found in fable's review, 2026-11-29.
            note("This window already has \(scene.scene.script.count) "
                 + "statement(s), and recovering into it would interleave "
                 + "two figures. Save or clear this script first, then "
                 + "File ▸ Recover Last Session.")
            return
        }
        for line in lines { submit(line) }
        // **THE FILE GOES, because the work is no longer missing.** It will
        // be written again by the next statement, which is the recovered
        // session itself.
        SessionRecovery.clear(in: base)
        note("Recovered \(SessionRecovery.describe(lines)). Save it with ⌘S "
             + "to keep it somewhere you can find.")
    }

    /// **THE STATEMENTS A RUN IS ABOUT, CARRYING WHAT THE SCRIPT FROZE.**
    ///
    /// An `Echo` holds canonical LINES, and a line is text: `Canon.parse`
    /// hands it back with `bindings` empty whatever the file said. So the
    /// four side-effect runners asked `FrozenRecords.isFrozen` of a
    /// statement that could not have a record, the answer was always false,
    /// and the app recomputed every frozen measurement and annotation on
    /// open — the defect `FrozenRecords.swift` was written to prevent, and
    /// an invisible one, because the margin showed the record from the file
    /// while the figure used a number computed today.
    ///
    /// The record comes from `replayBindings`, the same map
    /// `frozenResolution` reads, so the runners and the freezer cannot
    /// disagree about what a line brought with it.
    ///
    /// **A STATEMENT TYPED NOW HAS NO RECORD AND MUST NOT BE GIVEN ONE**:
    /// it is being frozen, not replayed, and treating it as frozen would
    /// stop the app computing anything at all.
    private func statements(of echo: CommandLayer.Echo) -> [Statement] {
        echo.lines.compactMap { line in
            guard var st = try? Canon.parse(line) else { return nil }
            if let carried = replayBindings[st.render()] {
                st.bindings = [carried]
            }
            return st
        }
    }

    /// **WHAT A VAGUE TERM MEANT IN THIS STRUCTURE** (§6), or nil.
    ///
    /// `gawp-cli run --out` was the only production caller of
    /// `frozenCofactor`, so `show the cofactor` carried a binding when a
    /// script was exported from the command line and carried the bare word
    /// when the same figure was made here. §6's whole argument is that the
    /// reader of a figure can tell what a word meant on the day it was
    /// drawn, and the app is where figures are drawn.
    ///
    /// Both terms through one function, so a third cannot be added to the
    /// CLI alone: `SelectionEngine`'s two freezers are the readers, and
    /// this is the one place the app asks them.
    /// **`re-resolve` REPLACES A FROZEN RECORD (§6), and this said so and
    /// did nothing.**
    ///
    /// It printed "its frozen value is replaced" and left the record on the
    /// card, the stale number in the margin and the old residues in the
    /// figure. The one verb whose whole job is to correct an out-of-date
    /// answer was itself giving a plausible wrong one, which is R2 at its
    /// sharpest. Found in fable's end-to-end review, 2026-11-29.
    ///
    /// Three places hold a record and all three are released: the pre-pass
    /// set that decides what counts as frozen, the map of records the FILE
    /// brought, and the cards ⌘S writes. Releasing two of the three would
    /// be this project's signature defect in a new place.
    private func reResolve(_ st: Statement) {
        let subject = st.object?.text ?? ""
        let key = subject.lowercased()
        guard !key.isEmpty else { return }
        // From here on nothing about this subject is frozen, so every
        // rebuild recomputes it.
        reResolved.insert(key)
        // And the record the file brought goes with it, or
        // `frozenResolution` hands the stale one straight back to the next
        // card.
        for line in replayBindings.keys {
            if let s = try? Canon.parse(line),
               FrozenRecords.subject(of: s) == key {
                replayBindings.removeValue(forKey: line)
            }
        }
        let touched = script.release(subject: key)
        guard !touched.isEmpty else {
            // NAMED, not a shrug. The CLI's lesson about `unalign`: the
            // message says what was looked for rather than announcing a
            // state of the session.
            note("Nothing in this script holds a frozen record for "
                 + "\(subject), so there is nothing to re-resolve.")
            return
        }
        // WHERE THE NEW ANSWER COMES FROM. A rebuild re-derives everything
        // the script produces, and `recordAssertions` fills
        // `annotationRecords` as it goes — so the figure and the record are
        // the same resolution rather than two.
        rebuildFromScript()
        var replaced = 0
        for id in touched {
            guard let card = script.cards.first(where: { $0.id == id }),
                  let fresh = annotationRecords[card.line] else { continue }
            try? script.freeze(id, to: [fresh])
            replaced += 1
        }
        var said = "Re-resolved \(subject) against the structure as it is "
                 + "now: \(replaced) of \(touched.count) record(s) replaced"
        // **A RELEASED RECORD IS SAID OUT LOUD.** A measurement's record is
        // frozen by the command layer and not by this pass, so its card
        // comes back stating nothing until the line runs again — which is
        // honest, and silence about it would not be.
        if replaced < touched.count {
            said += ", the rest released rather than guessed at"
        }
        note(said + ".")
        // The crash copy holds the script, and the script just changed.
        writeRecovery()
    }

    /// **WHAT AN `annotate` IN THIS RUN RESOLVED TO**, keyed by its line.
    ///
    /// `recordAssertions` runs before `CommandLayer.run` builds the card, so
    /// the record exists before there is anywhere to put it. Carried in a
    /// slot rather than computed again by `frozenResolution`, for the reason
    /// written there: two calls to a freezer are two answers that can
    /// differ. Cleared by the next run.
    @State private var annotationRecords: [String: FreezeBinding] = [:]

    private func frozenResolution(of statement: Statement) -> FreezeBinding? {
        // **A RECORD THE SCRIPT BROUGHT WINS OVER A FRESH ONE.** §6: "replay
        // uses the frozen binding". Checked before the text guard below,
        // because a published binding can name a term this app would not
        // freeze at all today.
        if let carried = replayBindings[statement.render()] {
            return carried
        }
        // **AN `annotate` FROZEN A MOMENT AGO BY `recordAssertions`**, which
        // resolved the selection and therefore knows the answer. See
        // `annotationRecords`.
        if let fresh = annotationRecords[statement.render()] {
            return fresh
        }
        // **THE WORD IS CHECKED BEFORE THE ENGINE IS BUILT.** Constructing
        // a `SelectionEngine` builds a neighbour grid over every atom, and
        // this runs once per statement a user types — so building one to
        // discover that `show the protein as cartoon` names no vague term
        // would put an O(atoms) pass on the typing path of a 23,694-atom
        // structure for nothing.
        let text = statement.object?.text.lowercased() ?? ""
        guard text.contains("cofactor") || text.contains("co-factor")
                || text.contains("pocket") || text.contains("active site")
                || text.contains("binding site")
                || text.contains("symmetry mate")
                || text.contains("crystal contact") else { return nil }
        guard let s = structure else { return nil }
        // **THE CRYSTAL COPIES FREEZE TOO** — §1.3. Before the engine is
        // built, because this one needs no selection: the set comes from the
        // operators and the atoms, not from resolving a noun.
        if SceneState.namesSymmetryMates(statement),
           let record = SymmetryExpander.frozenRecord(
            of: s, within: SceneState.symmetryRadius(statement) ?? 5.0) {
            return FreezeBinding(subject: statement.object?.text,
                                 resolution: record,
                                 stamp: AssertedAnnotation.stampToday())
        }
        let engine = SelectionEngine(structure: s)
        if let cofactor = engine.frozenCofactor(of: statement) {
            return FreezeBinding(subject: statement.object?.text,
                                 resolution: cofactor,
                                 stamp: AssertedAnnotation.stampToday())
        }
        if let pocket = engine.frozenPocket(of: statement), !pocket.isEmpty {
            // The same stamp `gawp-cli` writes, from the same function, so
            // a figure's provenance does not depend on which binary drew it.
            return FreezeBinding(subject: statement.object?.text,
                                 resolution: pocket,
                                 stamp: SelectionEngine.pocketStamp(engine))
        }
        return nil
    }

    /// Runs a `measure` statement and keeps its result.
    ///
    /// THROUGH `LoadDefaults.evaluate`, which is the CLI's own dispatch and
    /// now lives in `GAWPStyle`. A second measurement path would disagree
    /// with the first about what `measure the distance between X and Y`
    /// means, and the figure and the table would then print different numbers
    /// for the same script line — the exact drift the app's engine records
    /// having already suffered once with `SceneRenderer`.
    /// **TAKES STATEMENTS, NOT LINES AND NOT AN ECHO.**
    ///
    /// A rebuild has to re-derive what these produce — see the note in
    /// `rebuildFromScript` — and an `Echo` is a thing the command layer
    /// makes from an utterance, which a rebuild does not have. So the first
    /// version took `[String]`, and **a line is text, and text carries no
    /// bindings**: every statement these runners saw arrived from
    /// `Canon.parse` with `bindings` empty, which made
    /// `FrozenRecords.isFrozen` vacuously false and every frozen
    /// measurement and annotation recomputed on open — the exact defect
    /// `FrozenRecords.swift` was written to prevent. A statement carries
    /// its own record, and a card already holds one.
    private func recordMeasurements(_ statements: [Statement]) {
        guard let s = structure else { return }
        for st in statements where st.verb == .measure {
            // The same rule as an annotation: a measurement's frozen number
            // is a dated claim, and numbers are what people copy.
            if FrozenRecords.isFrozen(st, reResolved: reResolved) {
                note(FrozenRecords.note(for: st))
                continue
            }
            guard let result = LoadDefaults.evaluate(
                st, in: s, antecedent: scene.scene.lastSelection) else {
                // A measurement that cannot resolve is NOT recorded as a
                // blank row. §3's frozen record is a claim about a number
                // that exists; an empty row in the Sheet would look like a
                // measurement that came out null rather than one that never
                // happened.
                //
                // **BUT IT IS SAID OUT LOUD.** This was a bare `continue`:
                // the measurement vanished with no row, no card and no
                // message, while `gawp-cli` printed a full explanation of
                // the same failure. A user typing `measure the centre of
                // mass of the ligand` got silence from the app and a
                // paragraph from the CLI.
                note(LoadDefaults.refusal(for: st))
                continue
            }
            measurements.append(result)
            // **AND THE RESIDUES IT IS TO**, the same default the CLI
            // applies, in the same words, from the same function. Marc,
            // 2026-12-13: *"interactions should show residues that bond by
            // default."* Applied to the scene rather than appended to the
            // script, which is what `gawp-cli` does with it: the Pocket
            // button still submits its own card, and `notOverwriting`
            // keeps the two from arguing.
            for line in LoadDefaults.impliedLines(for: st,
                                                  notOverwriting: statements) {
                guard let implied = try? Canon.parse(line) else { continue }
                _ = scene.apply(implied)
                note("default · \(line)")
            }
            // THE SAME SLOT, so the newest answer wins rather than the
            // newest MEASUREMENT winning forever over everything else.
            let record = result.frozenRecord
            let cut = record.range(of: " · ")
            liveAnswer = .init(
                value: cut.map { String(record[..<$0.lowerBound]) } ?? record,
                criteria: cut.map { String(record[$0.upperBound...]) } ?? "")
        }
        contents.tableRowCount = measurements.count
    }

    /// **What is being typed after `load`, if anything.**
    ///
    /// Completions are offered for one verb because one verb takes an
    /// accession. Offering them everywhere would mean a list under the
    /// cursor while someone types `colour the protein by B-factor`, which is
    /// the "helpful" autocomplete everyone turns off.
    static func loadPrefix(_ utterance: String) -> String? {
        let t = utterance.trimmingCharacters(in: .whitespaces)
        guard t.lowercased().hasPrefix("load") else { return nil }
        let rest = t.dropFirst(4).trimmingCharacters(in: .whitespaces)
        // A path is not an accession and must not be completed as one.
        guard !rest.contains("/"), !rest.contains("\"") else { return nil }
        return rest
    }

    /// The accessions that ship inside the app, for offline completion.
    ///
    /// Read from the bundle rather than listed in code, so a fixture added
    /// to `fixtures/cif` is completable without anyone remembering to put it
    /// in a second place.
    static func bundledAccessions() -> [String] {
        guard let res = Bundle.main.resourceURL else { return [] }
        let dir = res.appendingPathComponent("fixtures/cif")
        let files = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil)) ?? []
        return Array(Set(files
            .filter { ["cif", "bcif"].contains($0.pathExtension.lowercased()) }
            .map { $0.deletingPathExtension().lastPathComponent.uppercased() }))
    }

    /// **Local completions now; remote ones shortly, if allowed.**
    ///
    /// The local half is synchronous and unconditional: `DATASOURCES.md`
    /// §1.1 says the app works fully with the network off, so what is on
    /// this Mac is never gated on what is not.
    ///
    /// The remote half is debounced because it is a request per keystroke
    /// otherwise, and §1.2 counts every one of those. 250 ms is long enough
    /// that typing `1ubq` makes one request rather than four, and short
    /// enough to feel like the list is keeping up.
    private func updateCompletions() {
        completionTask?.cancel()
        guard let prefix = Self.loadPrefix(utterance) else {
            completions = []
            return
        }
        let suggester = AccessionSuggester(
            bundled: Self.bundledAccessions(),
            cached: Self.structureCache()?.accessions ?? [])
        completions = suggester.local(matching: prefix)
        // Nothing to look up, and nothing worth a round trip for one letter.
        guard prefix.count >= 2, !requests.airGapped else { return }
        completionTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let policy = NetworkPolicy(
                airGapped: requests.airGapped,
                standingConsent: [.accession],
                allowedHosts: ["search.rcsb.org"])
            let remote = await suggester.remote(
                matching: prefix, policy: policy, ledger: ledger,
                transport: URLSessionTransport())
            guard !Task.isCancelled,
                  Self.loadPrefix(utterance) == prefix else { return }
            // Local first, always: a structure already on this Mac opens
            // instantly and a remote one does not.
            completions = suggester.local(matching: prefix) + remote
        }
    }

    /// Accepts a completion, leaving the caret after a finished statement.
    private func accept(_ s: AccessionSuggester.Suggestion) {
        utterance = "load \(s.accession)"
        completions = []
    }

    /// **Re-transforms the map when the script changes the sharpening.**
    ///
    /// Sharpening happens during the FFT, so it cannot be applied to a map
    /// that already exists: the reflections have to go through again. That is
    /// why this needs the file the map came from, and why a map opened from
    /// a CCP4 — which carries no reflections — cannot be sharpened at all,
    /// which is said rather than ignored.
    private func reapplySharpening() {
        let wanted = scene.scene.mapSharpenB
        guard wanted != mapSharpenB, let url = mapURL else { return }
        guard url.pathExtension.lowercased() == "mtz" else {
            problem("`sharpen` needs structure factors. "
                 + "\(url.lastPathComponent) is a map, not reflections, so "
                 + "there is nothing to transform again.")
            mapSharpenB = wanted
            return
        }
        do {
            let (map, how) = try MapFile.read(contentsOf: url,
                                              sharpenB: wanted)
            volumeMap = map
            mapSharpenB = wanted
            note("Re-transformed at \(wanted) Å²: \(how)")
        } catch {
            note("Could not re-transform \(url.lastPathComponent): \(error)")
        }
    }

    /// Freezes any `annotate` statement in this echo into residues.
    ///
    /// Through `AssertedAnnotation.freeze`, which `gawp-cli` also calls: the
    /// author-numbering rule, the skipped-and-counted unnumbered residue and
    /// the `expectedCompID` that makes a renumbering detectable are one copy,
    /// not two.
    /// `align X to Y`, `unalign X`, `compare X with Y`.
    ///
    /// **NON-DESTRUCTIVE, which is what makes `unalign` exact.** `Aligner`
    /// records a transform and never moves a coordinate, so `unalign` is a
    /// DELETION rather than an inverse transform — "align then unalign is
    /// bitwise identical" is true by construction instead of by careful
    /// arithmetic. Task 1.11's acceptance, honoured here by storing the
    /// alignment beside the set rather than rewriting the structure.
    /// **TAKES STATEMENTS, NOT LINES AND NOT AN ECHO.**
    ///
    /// A rebuild has to re-derive what these produce — see the note in
    /// `rebuildFromScript` — and an `Echo` is a thing the command layer
    /// makes from an utterance, which a rebuild does not have. So the first
    /// version took `[String]`, and **a line is text, and text carries no
    /// bindings**: every statement these runners saw arrived from
    /// `Canon.parse` with `bindings` empty, which made
    /// `FrozenRecords.isFrozen` vacuously false and every frozen
    /// measurement and annotation recomputed on open — the exact defect
    /// `FrozenRecords.swift` was written to prevent. A statement carries
    /// its own record, and a card already holds one.
    private func runAlignments(_ statements: [Statement]) {
        for st in statements {
            switch st.verb {
            case .align:
                guard let object = st.object,
                      let target = st.modifiers
                        .first(where: { $0.kind == .toTarget })?
                        .operands.first else { continue }
                let mobile = object.text, reference = target
                // LOUD WHEN A NAME WAS NEVER LOADED. Aligning onto something
                // the script never loaded is a mistake worth stopping for,
                // not a line to skip — the CLI says so too.
                guard structures.structure(mobile) != nil else {
                    note("align \(mobile) to \(reference): \(mobile) was never loaded")
                    continue
                }
                guard structures.structure(reference) != nil else {
                    note("align \(mobile) to \(reference): \(reference) was never loaded")
                    continue
                }
                do {
                    let a = try structures.align(mobile, to: reference)
                    alignments[mobile.lowercased()] = a
                    let chains = a.chainPairs
                        .map { "\($0.mobile)→\($0.reference)" }
                        .joined(separator: " ")
                    note(String(format: "Aligned %@ to %@ — RMSD %.2f Å over "
                                + "%d atoms", mobile, reference, a.rmsd,
                                a.residuePairs.count)
                         + (chains.isEmpty ? "" : ", chains \(chains)"))
                    rebuildFromScript()
                } catch {
                    note("align \(mobile) to \(reference) failed: \(error)")
                }
            case .unalign:
                guard let object = st.object else { continue }
                let name = object.text
                guard alignments[name.lowercased()] != nil else {
                    // The CLI records the same lesson: "nothing in this
                    // script is aligned" was printed by a run that had just
                    // aligned two structures, so the message names the
                    // member rather than the session.
                    note("\(name) is not aligned, so there is nothing to undo")
                    continue
                }
                structures.unalign(name)
                alignments.removeValue(forKey: name.lowercased())
                note("Unaligned \(name) — its coordinates were never moved, "
                     + "so this is exact.")
                rebuildFromScript()
            case .reResolve:
                reResolve(st)
            case .compare:
                runComparison(st)
            default:
                continue
            }
        }
    }

    /// `compare X with Y` — how different two structures are.
    ///
    /// SEPARATE FROM `align` ON PURPOSE. A comparison STATES a difference; a
    /// user who wanted them superposed has `align`, and conflating the two
    /// would mean a question silently moving the figure.
    private func runComparison(_ st: Statement) {
        guard let object = st.object else { return }
        let a = object.text
        guard let other = st.modifiers
                .first(where: { $0.kind == .toTarget })?.operands.first else {
            note("compare \(a): nothing to compare it with")
            return
        }
        guard structures.structure(a) != nil,
              structures.structure(other) != nil else {
            note("compare \(a) to \(other): both must be loaded first")
            return
        }
        do {
            let al = try structures.align(a, to: other)
            note(String(format: "%@ vs %@ — RMSD %.2f Å over %d residue pairs",
                        a, other, al.rmsd, al.residuePairs.count))
            // The alignment made to MEASURE the difference is dropped again:
            // `compare` answers a question and does not move the figure.
            structures.unalign(a)
        } catch {
            note("compare \(a) to \(other) failed: \(error)")
        }
    }

    /// `compute …` — SASA, secondary structure, Ramachandran.
    ///
    /// The arithmetic is `ComputeDispatch`, shared with `gawp-cli` so the two
    /// binaries cannot print different numbers for the same line. The app's
    /// only job is to say the answer where the user is looking.
    private func runComputations(_ echo: CommandLayer.Echo) {
        guard let s = structure else { return }
        for line in echo.lines {
            guard let st = try? Canon.parse(line), st.verb == .compute else {
                continue
            }
            if let r = ComputeDispatch.evaluate(st, in: s) {
                note(r.line)
            } else {
                // NAMED, not swallowed. A `compute` v1 has no answer for is
                // exactly the case where silence reads as a broken feature.
                note(ComputeDispatch.unsupported(
                    st.render(),
                    kind: (st.object?.text ?? "").lowercased()))
            }
        }
    }

    /// `spin the protein [about x|y|z]`, and `spin nothing` to stop.
    ///
    /// THE VERB THE APP ALONE CAN HONOUR. `gawp-cli` refuses it with "a
    /// still figure cannot spin", which is true of a PNG and false of a
    /// viewport — and the app was repeating a refusal written for the other
    /// binary while holding the camera that makes it possible.
    ///
    /// `spin nothing` is the stop form because `select nothing` already is:
    /// a second spelling for "stop" would be a word the grammar does not
    /// have, and §4 is a closed verb list.
    /// **TAKES STATEMENTS, NOT LINES AND NOT AN ECHO.**
    ///
    /// A rebuild has to re-derive what these produce — see the note in
    /// `rebuildFromScript` — and an `Echo` is a thing the command layer
    /// makes from an utterance, which a rebuild does not have. So the first
    /// version took `[String]`, and **a line is text, and text carries no
    /// bindings**: every statement these runners saw arrived from
    /// `Canon.parse` with `bindings` empty, which made
    /// `FrozenRecords.isFrozen` vacuously false and every frozen
    /// measurement and annotation recomputed on open — the exact defect
    /// `FrozenRecords.swift` was written to prevent. A statement carries
    /// its own record, and a card already holds one.
    private func applySpin(_ statements: [Statement]) {
        for st in statements where st.verb == .spin {
            if let axis = Spin.axis(of: st) {
                spinAxis = axis
                note("Spinning about \(Spin.name(of: axis)). "
                     + "`spin nothing` stops it.")
            } else {
                spinAxis = nil
                note("Stopped spinning.")
            }
        }
    }

    /// **TAKES STATEMENTS, NOT LINES AND NOT AN ECHO.**
    ///
    /// A rebuild has to re-derive what these produce — see the note in
    /// `rebuildFromScript` — and an `Echo` is a thing the command layer
    /// makes from an utterance, which a rebuild does not have. So the first
    /// version took `[String]`, and **a line is text, and text carries no
    /// bindings**: every statement these runners saw arrived from
    /// `Canon.parse` with `bindings` empty, which made
    /// `FrozenRecords.isFrozen` vacuously false and every frozen
    /// measurement and annotation recomputed on open — the exact defect
    /// `FrozenRecords.swift` was written to prevent. A statement carries
    /// its own record, and a card already holds one.
    private func recordAssertions(_ statements: [Statement]) {
        // The records belong to THIS run. See `annotationRecords`.
        annotationRecords = [:]
        // **THE SILENT GUARD.** `annotate` with no structure loaded recorded
        // nothing and said nothing, so a script whose `load` had not yet
        // produced a structure lost every annotation in it without a word.
        // R2: a missing feature must be loud.
        guard let s = structure else {
            for st in statements where st.verb == .annotate {
                problem("`\(st.render())` could not be recorded: "
                        + "no structure is loaded")
            }
            return
        }
        for st in statements {
            guard st.verb == .annotate,
                  let object = st.object,
                  let name = st.modifiers
                      .first(where: { $0.kind == .asName })?.operands.first
            else { continue }
            // **A FROZEN RECORD STANDS.** §6 gives `re-resolve` as the one
            // way to update one, and the app used to recompute every
            // annotation from the current structure — so a script carrying
            // a frozen resolution showed a different answer beside the line
            // that stated it, with nothing saying which was which.
            if FrozenRecords.isFrozen(st, reResolved: reResolved) {
                note(FrozenRecords.note(for: st))
                continue
            }
            let engine = SelectionEngine(structure: s)
            let selection = (try? engine.resolve(object))
                ?? Selection(universe: s.atomCount, atoms: [])
            let frozen = AssertedAnnotation.freeze(
                selection: selection, text: name, in: s,
                // An annotation with no subject is a claim about nothing;
                // `?` is what `gawp-cli` records when it has no identifier
                // either, so the two agree rather than one inventing a name.
                structureID: structureName ?? "?")
            // LOUD WHEN IT RESOLVED TO NOTHING. R2: the user believes they
            // have recorded something, and an empty assertion that says
            // nothing is the one case where silence actively misleads.
            if frozen.annotation.residues.isEmpty {
                problem("`\(name)` resolved to no residues — nothing was recorded")
                continue
            }
            assertions.append(frozen.annotation)
            // **AND THE RECORD GOES INTO THE SCRIPT.** `gawp-cli` has
            // frozen every annotation into a `-> v1 · 7 residue(s): …`
            // line since Phase 3; the app wrote none, so the amber row §3
            // specifies never appeared for an `annotate`, a saved script
            // stated no record, and `re-resolve` had nothing to replace.
            //
            // KEPT HERE AND READ BY `frozenResolution`, rather than frozen
            // a second time when the card is made: two calls to the
            // freezer are two answers that can differ, which is the
            // divergence this file keeps being repaired for.
            annotationRecords[st.render()] = FreezeBinding(
                subject: nil,
                resolution: AssertedAnnotation.frozenRecord(
                    of: frozen.annotation, unnumbered: frozen.unnumbered),
                stamp: AssertedAnnotation.stampToday())
            var said = "\(name): \(frozen.annotation.residues.count) residue(s)"
            if frozen.unnumbered > 0 {
                said += ", \(frozen.unnumbered) with no author number and "
                      + "therefore not frozen"
            }
            note(said)
            // The ribbon redraws with the new lane.
            ribbon = Self.ribbon(for: s, asserting: assertions)
        }
    }

    /// How many atoms a statement's object resolves to, or nil when the
    /// question does not apply.
    ///
    /// Fills `SceneEffect.atomsAffected`, which the script workspace has
    /// always been ready to display and which nothing ever set. `run` cannot
    /// compute it -- it has no structure -- so the caller supplies it, the
    /// same shape as the translator seam.
    ///
    /// NIL RATHER THAN ZERO when there is no structure or no object: zero is
    /// a CLAIM, and "this line touched no atoms" is a different statement
    /// from "nobody asked". The workspace shows the count only when there is
    /// one, so a nil simply omits it.
    private func atomsAffected(by st: Statement?) -> Int? {
        guard let st else { return nil }
        return atomsAffected(by: st)
    }

    private func atomsAffected(by st: Statement) -> Int? {
        guard let s = structure, let object = st.object else { return nil }
        // Verbs whose object is a KIND rather than a selection: `compute the
        // solvent accessible surface` names what to compute, and resolving
        // it as a selection would report a meaningless number beside it.
        // One list, shared with the two reporters — see
        // `Verb.objectIsNotAnAtomSelection`.
        if st.verb.objectIsNotAnAtomSelection { return nil }
        guard let sel = try? SelectionEngine(structure: s).resolve(object) else {
            return nil
        }
        return sel.count
    }

    /// **THE ANSWER TO `count the waters`**, in the unit the noun asks
    /// about. See `Tally` and `Verb.count`.
    ///
    /// Nil when nothing is loaded, which the card distinguishes from zero:
    /// zero is a real answer to "how many waters" and must not also mean
    /// "there is no structure".
    private func tally(of st: Statement) -> String? {
        guard st.verb == .count, let s = structure, let object = st.object
        else { return nil }
        var engine = SelectionEngine(structure: s)
        engine.rankingProperty = st.modifiers
            .first { $0.kind == .byProperty }?
            .canonical.replacingOccurrences(of: "by ", with: "")
        guard let sel = try? engine.resolve(object) else { return nil }
        let entity = object.nounPhrase?.entity ?? .atoms
        let t = s.tally(sel, as: Tally.unit(for: entity))
        // **THE CARD IS THE RECORD; THE LINE IS THE SURFACE.** Kept from
        // the one resolve rather than resolved a second time for the line,
        // and kept as the two PARTS rather than split back out of the
        // formatted sentence. See `note(_:)`, which says the same thing.
        lastTally = t.parts(noun: Tally.noun(for: entity))
        return t.sentence(noun: Tally.noun(for: entity))
    }



    /// **THE SESSION IS THE SCRIPT, WRITTEN TO A FILE THE USER PICKS.**
    ///
    /// Marc picked this off fable's E.7 list on 2026-11-27 as the biggest
    /// single gap: *"right now closing GAWP loses the figure"*. ⌘S was
    /// bound to Export Figure and nothing in the app wrote the script
    /// anywhere, so a morning's work left the building as a PNG or not at
    /// all.
    ///
    /// **THERE IS NOTHING TO SERIALISE BEYOND THE SCRIPT**, and that is not
    /// a shortcut — it is the one claim §1 has been making since Phase 1.
    /// Every visible state change writes a statement, so the statements ARE
    /// the session: the structure it loaded, the styles, the colours, the
    /// selections, the camera. A session format carrying anything else
    /// would be a second, hidden record of the same state, and the first
    /// time the two disagreed the figure would not be reproducible from
    /// either.
    ///
    /// So the file is a `.gawp` script, which the app and `gawp-cli` both
    /// already read, and reopening a session is opening a script. No new
    /// format, no migration, and a session a colleague can read in a text
    /// editor.
    ///
    /// **THROUGH A SAVE PANEL, because a sandboxed app has no writable
    /// place of its own.** The entitlement covers what the user points at
    /// and nothing else. A session written into the container's caches
    /// would be invisible to them and deleted by the system when space ran
    /// short, which is the worst of the three places this could go.
    ///
    /// A `load "<path>"` line is called out when it is there: the session
    /// will reopen and GAWP will not be allowed to read that file again
    /// without being pointed at it, because security scope does not
    /// survive a relaunch. An accession does not have the problem — `load
    /// 1ubq` comes back from the cache or the network.
    private func saveSession(named: String?) {
        // **THE CARDS, NOT THE JOURNAL.** `scene.scene.script` is an
        // append-only record of what was applied, and a load's opening look
        // is applied inside the load's own handling — so the journal reads
        //
        //     show the protein as cartoon
        //     colour the protein by rainbow
        //     load "…/1crn.cif"
        //
        // and the two lines GAWP wrote itself are dead on replay: applied
        // before any structure exists, they style nothing and say nothing.
        // The figure only survives because `load` re-applies the defaults.
        // §1 held by luck rather than by the script, and R2 broken at the
        // same time.
        //
        // `ScriptWorkspace.text()` is the window's own script and is in the
        // right order, with §11's header, `# off:` for a disabled line and
        // the frozen bindings indented. `--printscript` has printed both
        // beside each other since it was written and calls this one "the
        // file that would be saved"; it was the harness that was right.
        //
        // Found 2026-11-28 by replaying a session GAWP had saved. V1_4 §6.
        let lines = script.activeStatements.map { $0.render(locale: .enGB) }
        guard !lines.isEmpty else {
            problem("There is nothing to save yet: the session has no "
                 + "statements in it.", head: "Nothing to save")
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "gawp")
                                     ?? .plainText]
        panel.nameFieldStringValue =
            (named ?? structureName?.lowercased() ?? "session") + ".gawp"
        panel.message = "\(lines.count) statement(s) — the script is the "
            + "session, and opening this file brings it back."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // **THE SCRIPT'S OWN TEXT, through `Script.parse`.** §11's format
        // has comments, continuation lines and frozen `->` bindings, and
        // the app joining lines with newlines would be a second writer of
        // a format `Script.text` already owns — which is how two readers
        // of the same file come to disagree about it.
        // One writer of §11's format, which `ScriptWorkspace` already is.
        let canonical = script.text()
        do {
            try (canonical + "\n").write(to: url, atomically: true,
                                          encoding: .utf8)
        } catch {
            problem("The session could not be written to "
                 + "\(url.lastPathComponent): \(error.localizedDescription)",
                    head: "Not saved")
            return
        }
        // **THE CRASH COPY GOES, because the session is saved now.** Leaving
        // it would offer to recover work that is sitting in a file the user
        // chose, and a safety net that fires when nothing has fallen is one
        // people learn to ignore.
        if let base = Self.recoveryBase { SessionRecovery.clear(in: base) }
        var said = "Saved \(lines.count) statement(s) to "
            + "\(url.lastPathComponent). Open it to bring this session back."
        // The one thing that will not come back on its own.
        let picked = lines.filter {
            $0.hasPrefix("load \"") || $0.contains(" load \"")
        }
        if !picked.isEmpty {
            said += " It loads \(picked.count) file(s) by path; reopening "
                + "will ask you to point GAWP at them again, because macOS "
                + "does not let a sandboxed app keep that permission across "
                + "a relaunch."
        }
        note(said)
    }

    private func compile() {
        // **THE NAMES THE SESSION KNOWS.** `CommandLayer.resolves` refuses a
        // bare name nothing has bound, which is right for a typo and wrong
        // for a name the user created: `call that the patch` binds one, and
        // with an empty `known` set the very next line — `show the patch` —
        // came back "Not understood".
        //
        // So `call` ran, reported success, and the name it made was unusable
        // in the binary that made it. `gawp-cli` passes its own registry and
        // has always worked. Found by running one script through both and
        // diffing what each said, for the fourth time in this release.
        pending = CommandLayer.compile(
            utterance,
            known: Set(scene.scene.names.keys),
            // **`zoom in` IS RESOLVED AGAINST THE LIVE CAMERA.** See
            // `CommandLayer.relativeZoom` and
            // `FrameCounter.cameraDistance`.
            cameraDistance: FrameCounter.shared.cameraDistance)

        // **TIER 2, WHICH THIS BINARY HAS NEVER HAD.**
        //
        // `CommandLayer.compile` takes a `translate:` closure and the app
        // passes none at any of its three call sites, so the command bar has
        // been canonical English only: `gawp-cli translate "make the protein
        // look like a cartoon"` answers `show the protein as cartoon`, and
        // the same words typed here are refused. A sandboxed build cannot
        // spawn the CLI's Python server or ship its 3.2 GB checkpoint, so
        // the seam had nothing to fill it with.
        //
        // NOT passed as `translate:`, deliberately. That closure is
        // synchronous because the CLI blocks on a pipe; this compile runs on
        // the main actor between a keystroke and the next frame. So the
        // synchronous compile stands exactly as before and the model is
        // asked afterwards, off the main actor, only when nothing understood
        // the line.
        //
        // OFFERED, NEVER APPLIED. §7 requires the canonical sentence to be
        // shown before it is committed, and the suggestion is rendered by
        // the PARSER rather than echoed from the model, so what is offered
        // is exactly what would run.
        if case .notUnderstood = pending?.problem {
            askTheModel(about: utterance)
        }
    }

    /// Asks the on-device model what a line was meant to say, and OFFERS the
    /// answer. Never applies it.
    ///
    /// **TWO CALLERS, ON MARC'S RULING OF 2026-11-26.** The first is a line
    /// nothing understood, which is where this started. The second is a line
    /// that PARSED and then resolved to nothing — `show CB atoms as spheres`
    /// before `CB` was a word, `select the lysines` before `lysines` was —
    /// and fable measured that case at 21.4% of 323 plausible sentences,
    /// against 36.5% that worked. It was the single largest band, and the
    /// model never saw one of them: a statement that parses was success, so
    /// the only thing that asked for help was a sentence the PARSER had
    /// already rejected. The half of the language most likely to need the
    /// model was the half it was never shown.
    private func askTheModel(about request: String) {
        guard OnDeviceTranslator.isAvailable else { return }
        // **WHAT "STALE" MEANS, now that there are two callers.**
        //
        // The check below used to be `utterance == request`, which worked
        // while the only caller passed the user's own words. The second
        // caller passes the CANONICAL LINE — `hide water`, not `delete the
        // waters` — so that comparison could never be true, and every
        // suggestion for an empty result would have been computed, waited
        // for, and silently dropped. A guard that cannot pass.
        //
        // What it is actually asking is "has the user typed something else
        // since?", so that is what it compares: the box as it was when the
        // question was asked, against the box now.
        let typedWhenAsked = utterance
        // **AN OFFER THAT SELECTS NOTHING IS NOT AN OFFER.**
        //
        // The suggestion has always been validated by PARSING, which
        // catches prose and invented verbs and misses the commonest
        // wrong answer a language model gives: a well-formed sentence
        // about a thing that is not there. `show me the hydrophobic
        // core` came back `show the hydrophobic core as sticks` —
        // grammatical, parseable, and naming a noun no structure has.
        //
        // So the offer is resolved against the LOADED structure as
        // well. Fable measured the same gap from the other side and put
        // it second on its list; it costs one selection per suggestion,
        // on a path that has already spent half a second in the model.
        let subject = structure
        // A plain capture, not `[weak self]`: this is a SwiftUI
        // `View` struct, and `@State` reads through a reference box, so
        // the staleness check below still sees what the user has typed
        // since.
        Task {
            let line = await OnDeviceTranslator.suggestion(
                for: request,
                verbs: GrammarVocabulary.verbs,
                entities: GrammarVocabulary.entities,
                styles: GrammarVocabulary.styles,
                decorations: GrammarVocabulary.decorationHeads,
                flags: GrammarVocabulary.flags,
                validate: { text in
                    guard let st = try? Canon.parse(text) else { return nil }
                    // **AND AN OFFER GAWP WOULD REFUSE ON RETURN IS NOT AN
                    // OFFER EITHER.** Measured 2026-12-01, one request per
                    // member of the vocabulary: the model answered `select
                    // residues with positive charge`, `show the protein as
                    // surface with see-through by 60` and `show the ligand
                    // as sticks with fill bases`. All three parse — `with`
                    // takes any words — and all three are refused by
                    // `UnknownClause` the moment they are submitted. So the
                    // bar said "Did you mean" and then said no.
                    if UnknownClause.refusal(for: st) != nil { return nil }
                    // **RESOLVED BY THE RULE THE REST OF THE APP USES, not by a
                    // copy of half of it.**
                    //
                    // This read `engine.resolve(object)` for EVERY statement
                    // with an object and dropped the offer when it threw or
                    // came back empty. But the object of `measure hydrogen
                    // bonds between …` is the words "hydrogen bonds"; of
                    // `turn the view …`, the view; of `call that the rim`,
                    // a name nobody has bound yet; of `load 1ubq`, an
                    // accession. None is an atom selection and every one
                    // throws. So with a structure loaded — the only time
                    // anyone types a request — the model could offer `show`,
                    // `hide`, `colour`, `select`, `label` and `count`, and
                    // NOTHING ELSE: no measurement, no camera, no alignment,
                    // no load, whatever it answered. Half the verbs were
                    // unreachable from English and no message said so.
                    //
                    // `UnappliedStatements.forEmptyResolution` is the one
                    // place that knows which verbs name atoms
                    // (`Verb.objectIsNotAnAtomSelection`, the labels, a
                    // style after `hide`, the figure's ground). It is what
                    // `gawp-cli run` reports with, and now what decides
                    // this.
                    if let s = subject {
                        let engine = SelectionEngine(structure: s)
                        let dead = UnappliedStatements.forEmptyResolution(
                            statements: [st],
                            resolve: { object, record in
                                do {
                                    return .count(try engine.resolve(
                                        object, honouringRecord: record).count)
                                } catch let e as SelectionError {
                                    return .refused(e.description)
                                } catch {
                                    return .count(1)
                                }
                            })
                        if !dead.isEmpty { return nil }
                    }
                    return st.render()
                })
            guard let line else { return }
            await MainActor.run {
                // DROPPED IF THE USER HAS MOVED ON. A suggestion for a
                // sentence they have already replaced is noise.
                guard utterance == typedWhenAsked else { return }
                // A question is shown as one; a statement is offered.
                note(line.lowercased().hasPrefix("ask:")
                     ? String(line.dropFirst(4))
                         .trimmingCharacters(in: .whitespaces)
                     : "Did you mean `\(line)`?")
            }
        }
        // **"NOT UNDERSTOOD" WHEN THE ENGINE CAN SAY SOMETHING BETTER.**
        //
        // `CommandLayer.resolves` refuses a name nothing has bound, which is
        // right for a typo and useless for a VAGUE TERM. `hide the catalytic
        // triad` is refused here with a bare "not understood", while
        // `gawp-cli` runs the same line and explains:
        //
        //   'the catalytic triad' is a vague term (GRAMMAR.md §6) and GAWP
        //   has no resolver for it yet … §6 requires such a term to resolve
        //   ONCE and freeze its answer into the script, so a guess would be
        //   frozen into a published figure.
        //
        // The sentence already exists, in `SelectionEngine.Failure`, and the
        // app never reached it because the refusal happened first. Found by
        // the parity sweep: 19 statements where the app refused and the CLI
        // explained.
    }

    /// Says what a statement resolved to, when the answer is nothing.
    ///
    /// **Criterion 1.4 is "a hide that resolved nothing SAYS SO".** Letting
    /// the statement run was only half of it: applied in silence is worse
    /// than refused with a reason, because the figure does not change and
    /// nothing says why. The CLI prints
    ///
    ///     hide  the catalytic triad HID NOTHING: 'the catalytic triad' is a
    ///           vague term (GRAMMAR.md §6) …
    ///
    /// and this is the app's half of that sentence. Emitted as a card
    /// because a card is the surface the app already uses for everything it
    /// has to say.
    private func explainEmptyResult(_ line: String) {
        // **NOTHING LOADED IS THE LOUDEST CASE, AND IT WAS THE SILENT ONE.**
        //
        // `guard let s = structure` returned before saying anything, so a
        // statement typed into an empty window reported `applied` and
        // explained nothing:
        //
        //     applied show the protein as cartoon
        //                line: (the line says nothing)
        //
        // `applied`, about a figure with no atoms in it. R2 forbids exactly
        // that — a plausible wrong answer rather than a loud absence — and
        // this is the one case where the reason is certain, because with no
        // structure there is nothing any statement could have acted on.
        //
        // Found on 2026-11-28 by replaying a session GAWP had saved itself:
        // its first two lines are the load's defaults, journalled ahead of
        // the load (V1_4 §6), and they printed this.
        if structure == nil,
           let st = try? Canon.parse(line),
           st.object != nil,
           !st.verb.objectIsNotAnAtomSelection,
           st.verb != .load {
            // **AND THE MESSAGE SAYS WHAT ACTUALLY HAPPENS NEXT**, which
            // took three goes and one real fix to make true.
            //
            // It first ended "load one first and the line will work as
            // written". Measuring that before shipping it: `show the protein
            // as spheres` then a load of 1crn rendered a RIBBON, because
            // `applyLoadDefaults` wrote the opening look over the earlier
            // line without a word. So the message was changed to say the
            // line would be overwritten and to type it again.
            //
            // Then the overwrite itself was fixed — a default does not
            // overwrite a statement the author made, see
            // `applyLoadDefaults` — and the line DOES now take effect on
            // load: `visible=327 ribbon=0`, spheres, with the colour default
            // still applied because the script says nothing about colour.
            //
            // So it says that. The lesson is in the sequence rather than the
            // wording: a refusal's advice is a claim about behaviour, and
            // the only way to know it is true is to run it. V1_4 §6b.
            note("`\(st.render())` changed nothing yet: no structure is "
                 + "loaded, so there are no atoms for it to act on. It is "
                 + "in the script and takes effect as soon as one is there "
                 + "— `load 1ubq`, or File ▸ Open.")
            return
        }
        guard let s = structure,
              let st = try? Canon.parse(line),
              let object = st.object else { return }
        // Verbs whose object names a KIND rather than a selection answer for
        // themselves elsewhere; resolving those here would print a reason
        // for a question nobody asked.
        // **THE SAME LIST THE CLI USES**, which is now one list:
        // `Verb.objectIsNotAnAtomSelection`. It was written out here and in
        // `UnappliedStatements` and in `atomsAffected`, and the camera's
        // four verbs were added to none of the three — so `turn the view 90
        // degrees about y` turned the camera and then reported that it
        // "changed nothing: 'the view' is not an atom selection".
        //
        // A count of zero is an answer and is in that list for the same
        // reason: `count the disulfides` on a structure with none answers
        // "0", which is correct and is why somebody asked.
        if st.verb.objectIsNotAnAtomSelection { return }
        // TWO WAYS TO FAIL, and the engine uses both. A vague term THROWS
        // (`'the catalytic triad' is a vague term …`); an unknown literal
        // RESOLVES TO NOTHING and returns an empty selection. Catching only
        // the throw left the second case as bare "not understood", which is
        // how this read on its first run.
        // TWO WAYS TO RESOLVE TO NOTHING, and the engine uses both. A vague
        // term THROWS; an unknown literal returns an EMPTY selection.
        // Catching only the throw left half the cases silent.
        //
        // **AND IT IS NOT A SUCCESS, which is Marc's ruling of
        // 2026-11-26.** Saying so was half the fix; the other half is that
        // a line which resolved to nothing now ASKS THE MODEL what was
        // meant, exactly as a line nothing parsed does. Fable measured this
        // band at 21.4% of 323 plausible sentences against 36.5% that
        // worked — the largest single group — and the model saw none of
        // them, because parsing counted as understanding.
        do {
            let sel = try SelectionEngine(structure: s).resolve(object)
            if sel.count == 0 {
                note("`\(st.render())` changed nothing: "
                     + "`\(object.text)` selects no atoms in "
                     + "\(structureName ?? "this structure").")
                askTheModel(about: line)
            }
        } catch let e as SelectionError {
            note("`\(st.render())` changed nothing: \(e.description)")
            askTheModel(about: line)
        } catch {}
    }

    /// **Return runs a line that needed no interpreting.**
    ///
    /// §6's contract is "the compiled canonical script echoed *before
    /// anything runs*", and Return did exactly that: it compiled, showed the
    /// echo, and waited for ⌘Return or a click on `Run`. The contract is
    /// right when a MODEL normalised freeform English, because that is when
    /// the user genuinely needs to see what their words became and to refuse
    /// it before it touches the figure.
    ///
    /// It is friction with nothing behind it when the input was already
    /// canonical English that parsed exactly — which is every `load 1ubq`
    /// anyone will ever type. Marc's words were "loading a structure should
    /// not require a separate run click", and he is right: there is nothing
    /// to review.
    ///
    /// So the review step survives exactly where it earns its keep.
    /// `authoredWith` is non-nil only when a model produced the canonical
    /// form, and a `problem` means there is something to read rather than
    /// something to run. Opening a file already behaved this way — `open(_:)`
    /// compiles and runs — so this also removes a difference between two
    /// routes that should feel the same.
    private func submitLine() {
        compile()
        guard let echo = pending, echo.isRunnable,
              echo.authoredWith == nil else { return }
        run()
    }

    /// RUN the echo the user has now seen. The one place the app changes the
    /// scene, so §1's invariant holds by construction rather than by care.
    private func run() {
        guard let echo = pending else { return }
        // Every path that runs a statement passes here, which is why the
        // reset belongs here as well as in `submit`. See the note there.
        if OverlayLine.clears(.statement) { problemDismissed = false }

        // **A LINE THAT DID NOT PARSE SAYS WHY, HERE.**
        //
        // `CommandLayer.compile` reaches Tier 1 through `try? Canon.parse`,
        // so the parser's error is discarded at that `try?` and
        // `.notUnderstood` carries only the utterance. The app therefore
        // echoed the line back and said nothing, while `gawp-cli` ran the
        // same text and answered
        //
        //     "make" is not one of the 20 verbs (GRAMMAR.md §4).
        //
        // Typing ordinary English at the command bar is the likeliest way a
        // user meets a refusal, and it was the surface that explained least.
        // The parity sweep found this shape for VAGUE TERMS and it was fixed
        // one layer down; this is the parse-failure half.
        //
        // Noted rather than printed, because a card is the surface the app
        // uses for everything it has to say — and `note` is what the script
        // report reads, so both surfaces gain the sentence at once.
        //
        // **IT IS RAISED AFTER THE RUN, NOT HERE.** `CommandLayer.run` turns
        // `.notUnderstood` into its own card carrying THE UTTERANCE, and the
        // line shows the most recent problem of the act — so a reason raised
        // here was immediately outranked by a card that repeats the words the
        // echo is already showing. `make it pretty` read `Not run · make it
        // pretty` with the sentence that explains why sitting one card
        // earlier in the record. See `raiseParseReason`, called below.

        // A `load` statement is the ONE command that brings data in, and it
        // goes through here because §1's invariant allows no other route: the
        // viewport does not open files behind the script's back.
        //
        // Until this existed **the app could not load a structure at all** —
        // no reader call, no file path, and `structureName` and `ribbon` were
        // state that nothing ever assigned. Every surface built today rendered
        // empty because nothing could populate them, which is the gap that made
        // the other five moot.
        for line in echo.lines {
            // **PARSED, NOT SLICED.**
            //
            // This read `line.dropFirst(5)` and trimmed quotes off the ENDS,
            // which works for `load 1ubq` and for `load "/path/x.cif"` and
            // fails for `load "/path/x.cif" as the mutant`: the trailing
            // quote is no longer at the end, so the "accession" came out as
            //
            //     /path/x.cif" as the mutant
            //
            // quote and all. **`load <file> as <name>` therefore never
            // worked in the app** -- the file was not found, no name was
            // bound, and a later `align the mutant to wild type` answered
            // "the mutant was never loaded". `gawp-cli` runs the same script
            // correctly, because it reads the parsed statement rather than
            // the rendered text.
            //
            // The parser already knows which part is the path and which is
            // the name. Asking it is both shorter and right.
            guard let st = try? Canon.parse(line), st.verb == .load else {
                continue
            }
            let target = (st.object?.text ?? "")
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            guard !target.isEmpty else { continue }
            // `load x.cif as the mutant` -- the name the user chose, which is
            // what every later statement refers to.
            let given = st.modifiers
                .first { $0.kind == .asName }?.operands.first
            // **THE LOAD GOES INTO THE SCRIPT BEFORE IT RUNS.**
            //
            // `loadStructure` adopts the structure, which applies the load
            // defaults, which append `show …` and `colour …`. The load
            // line itself was appended much later, at the end of `run()`,
            // so every saved script read:
            //
            //     show the protein as cartoon
            //     colour the protein by chain
            //     load "1atp.cif"
            //
            // — the load LAST, behind the two lines that depend on it. §1
            // promises the script regenerates the figure, and a script
            // that styles a protein before loading one does not.
            //
            // **AN EARLIER ATTEMPT PUT THIS IN THE WRONG PLACE**, just
            // before `CommandLayer.run`, and changed nothing: the load has
            // already happened by then. Measured, reverted, and recorded
            // as open item 12 before this was found.
            loadedInThisRun.append(script.append(st))
            // See `pendingOpeningLook`: the defaults this load causes are
            // held until the `load` itself has reached the journal.
            deferringOpeningLook = true
            // **A TYPED MOLECULE TAKES THE OTHER ROUTE.**
            //
            // `loadStructure(named:)` asks the PDB for an accession, and
            // `CC(=O)Oc1ccccc1C(=O)O` is not one: it would be classified,
            // refused for its shape, and the reader told that it is not a
            // valid id — true, and no use to somebody who typed a molecule.
            let outcome: LoadOutcome
            if case .smiles(let text)? = st.object {
                outcome = loadSMILES(text, as: given)
            } else {
                outcome = loadStructure(named: target, as: given)
            }
            deferringOpeningLook = false
            // **AND IF IT DID NOT LOAD, THE LINE GOES AND THE RUN STOPS** —
            // here, before `CommandLayer.run` puts the same statement into
            // the journal as well. See `withdrawLoad`. Fable's A12.
            if outcome == .failed {
                withdrawLoad(target)
                loadedInThisRun.removeAll()
                utterance = ""
                pending = nil
                return
            }
        }

        applyStyleSheets(echo)
        // **WITH WHAT THE SCRIPT FROZE ATTACHED**, which is why these four
        // take statements. See `statements(of:)`.
        let running = statements(of: echo)
        runAlignments(running)
        runComputations(echo)
        applySpin(running)
        reportUnrunVerbs(echo)
        recordMeasurements(running)
        recordAssertions(running)
        // **A `with …` GAWP NEITHER DRAWS NOR COMPUTES IS REFUSED, not
        // applied.** Dropping the clause does not style a subset and fail
        // quietly: it styles EVERYTHING. `show residues with clashes as
        // sticks` put sticks on all 660 atoms of 1UBQ -- a figure of the
        // whole protein captioned as a subset. The CLI has refused this
        // since the clause was written; the app had no equivalent check.
        for line in echo.lines {
            guard let st = try? Canon.parse(line) else { continue }
            if let why = UnknownClause.refusal(for: st) {
                problem("`\(st.render())` REFUSED: \(why)")
                return
            }
            // **AN ALIGN NAMING A STRUCTURE NOBODY LOADED IS NOT RECORDED.**
            //
            // The app journalled it and said "the mutant was never loaded";
            // the CLI says the same and writes NO LINE. A script line for an
            // alignment that never happened is a claim about a superposition
            // in the artifact handed to a reviewer -- §3's whole point --
            // and replaying it would produce the same nothing while reading
            // as though two structures had been superposed.
            //
            // Distinct from `hide the catalytic triad`, which IS recorded:
            // that is a valid statement whose selection is empty, where this
            // names structures that do not exist in the session at all.
            if [.align, .unalign, .compare].contains(st.verb) {
                // `structures.structure(_:)` IS THE LOOKUP, not
                // `structures.names`. The first version compared lowercased
                // display names and refused `align the mutant to 1ubq` with
                // the mutant loaded -- the set holds names in a different
                // form, and the app already had the right lookup fifty lines
                // away, used by the message this duplicates.
                let names = ([st.object?.text] + st.modifiers
                    .filter { $0.kind == .toTarget }.flatMap(\.operands))
                    .compactMap { $0 }
                if let missing = names.first(where: {
                    structures.structure($0) == nil }) {
                    problem("`\(st.render())` REFUSED: `\(missing)` was never "
                         + "loaded, so there is nothing to \(st.verb.canonical). "
                         + "Loaded: \(structures.names.sorted().joined(separator: ", ")).")
                    return
                }
            }

            // **A `use` OF A STYLE SHEET THAT DOES NOT EXIST IS NOT
            // RECORDED EITHER**, for the same reason and found the same way.
            //
            // The app journalled `use there` and reported it APPLIED, then
            // said "No style sheet called there." underneath. The CLI
            // refuses it before applying anything. Both were telling the
            // user the truth; only the app's journal claimed a style had
            // been applied, which is what a replay or an embedded script
            // would carry forward.
            //
            // This stayed hidden because the CLI mislabelled its own
            // refusals as `applied` too, so the parity harness saw two
            // binaries agreeing. Fixing the CLI's label is what surfaced it.
            // **AND `sharpen` WITH NO MAP LOADED.** Third instance of the
            // same shape in one sweep: the app journalled it APPLIED and
            // then explained underneath that it "changed nothing", while
            // the CLI refuses it and names the remedy. Recording a sharpen
            // that never ran puts it in the embedded script, where a replay
            // would read as though the map had been sharpened.
            // **A LOAD OF A FILE GAWP CANNOT READ IS NOT RECORDED.**
            //
            // The app journalled it and reported APPLIED, then said "could
            // not be read" underneath — so a script replayed later contains
            // a load that loaded nothing, and the report claimed a structure
            // where there is none. The CLI does not journal it: its load
            // path `continue`s past the failure.
            //
            // Checked by EXTENSION, not by attempting the read: an accession
            // like `1ubq` has none and must pass through to the fetcher, a
            // `.gawp` script and a `.pml` are opened by other routes, and a
            // map has its own. Only a path whose extension is known and
            // wrong is refused here — which is the case a user meets by
            // dropping the wrong file, and is what this was found by.
            if st.verb == .load, let raw = st.object?.text {
                let path = raw.trimmingCharacters(
                    in: CharacterSet(charactersIn: "\"'"))
                let ext = (path as NSString).pathExtension.lowercased()
                let openable = StructureFile.readableExtensions
                    + MapFile.readableExtensions
                    + ["gawp", "pml", "cxc", "dcd"]
                if !ext.isEmpty, !openable.contains(ext),
                   path.contains("/") || path.contains(".") {
                    let readable = StructureFile.readableExtensions
                        .map { "." + $0 }.joined(separator: ", ")
                    problem("`\(st.render())` REFUSED: GAWP does not read "
                         + ".\(ext). It reads \(readable), maps as .ccp4, "
                         + ".mrc and .mtz, scripts as .gawp, .pml and .cxc, "
                         + "and trajectories as .dcd.")
                    return
                }
            }
            if st.verb == .sharpen, volumeMap == nil {
                problem("`\(st.render())` NOT APPLIED — no map is loaded. "
                     + "`load refine.mtz as the map` first "
                     + "(SYMMETRY_MAPS.md §2.1).")
                return
            }
            if st.verb == .use, let raw = st.object?.text {
                let wanted = StyleSheetStore.nameOf(raw)
                let sheet = StyleSheetStore.find(
                    wanted, bundle: Bundle.main.resourceURL)
                let usable = sheet.flatMap { sh in
                    (try? sh.validate(verbOf: { l in
                        (try? Canon.parse(l))?.verb.rawValue
                    })) != nil ? sh : nil
                }
                if usable == nil {
                    problem("No style sheet called \(wanted).")
                    return
                }
            }
        }
        // **`save the session` IS AN ACT ON THE OUTSIDE WORLD, NOT A LINE
        // OF THE FIGURE.** It is intercepted here, before the run that
        // would write it into the script.
        //
        // Writing it in would be a loop: the saved file would open, reach
        // its own `save the session`, and raise a save panel at the person
        // who had just opened it. The session's own filename is not part of
        // the figure either — `export`'s is, because a figure names where
        // it is published, and a session is the workbench and not the work.
        if echo.lines.count == 1,
           let st = try? Canon.parse(echo.lines[0]), st.verb == .save,
           case .noun(let n)? = st.object, n.entity == .session {
            saveSession(named: st.modifiers
                .first { $0.kind == .asName }?.operands.first)
            return
        }
        // **A RUN THAT THREW USED TO RETURN IN SILENCE**, so a statement
        // the command layer refused looked exactly like one it accepted:
        // the field cleared, no card appeared, nothing was said. Found in
        // fable's end-to-end review, 2026-11-29.
        let card: CommandLayer.Card
        do {
            card = try CommandLayer.run(
                echo, on: &scene, atomsIn: { atomsAffected(by: $0) },
                tallyOf: { tally(of: $0) },
                frozenBinding: { frozenResolution(of: $0) })
        } catch {
            problem("\(echo.lines.first ?? utterance) — \(error)")
            return
        }
        // SAID FOR EVERY LINE THAT RAN, per criterion 1.4.
        for line in echo.lines { explainEmptyResult(line) }
        cards.append(card)
        // **SHARPENING, AFTER THE STATEMENT IS APPLIED AND NOT BEFORE.**
        //
        // This ran above, among the other side effects, and it reads
        // `scene.scene.mapSharpenB`, which is written by `SceneState.apply`
        // — which had not run yet. So `sharpen the map by 50` reported
        // Applied and the map did not change, and the NEXT unrelated
        // statement re-transformed it and announced "Re-transformed at
        // 50 Å²" out of nowhere. Undoing a sharpen lagged the same way.
        // Found in fable's end-to-end review, 2026-11-29.
        reapplySharpening()
        // **AND NOW THE OPENING LOOK**, with the `load` ahead of it in the
        // journal rather than behind it. Before `liveScript` below, or the
        // harness reads a script missing the lines this just caused.
        if let opened = pendingOpeningLook {
            pendingOpeningLook = nil
            applyLoadDefaults(for: opened)
        }
        // **AFTER THE APPLY, NOT BEFORE.** See `InteractionTest.liveScript`:
        // refreshed at the top of `submit` it lagged by one statement, so
        // the harness read a script missing the line it had just caused.
        InteractionTest.liveScript = scene.scene.script
        // **AND THE GROUND THE SCRIPT STATED REACHES THE CANVAS.** One
        // place decides it — `SceneState.ground`, written only by `colour
        // the background in …` — and the viewport reads it here rather than
        // from a `FigureAppearance` built once at startup.
        // One resolver for the phrase, `FigureAppearance.groundColour`,
        // which exists because two of them disagreed about `in light grey`.
        CanvasWorkspace.adoptStatedGround(scene.scene.ground)
        // **AND THE CRASH COPY, after every statement.** `V1_3.md` §3: the
        // script was in the window and nowhere else until somebody pressed
        // ⌘S. See `SessionRecovery` — it writes silently and costs a few
        // hundred bytes of text.
        writeRecovery()
        // **AND A COUNT'S ANSWER GOES ON THE LINE THE USER READS.** The
        // card is the record, which is what `--script` compares across the
        // two binaries; the answer line is the surface. Both, because the
        // defect this project keeps repairing is the two having silently
        // become different things.
        if let t = lastTally {
            lastTally = nil
            liveAnswer = .init(value: t.value, criteria: t.criteria)
        }
        // **AND A `mutate` CHANGES THE ATOMS**, re-derived from the file so
        // the structure stays a function of the script. See
        // `applyMutations`.
        if echo.lines.contains(where: {
            (try? Canon.parse($0))?.verb == .mutate
        }) {
            applyMutations()
            if let m = lastMutation {
                lastMutation = nil
                let number = m.residue.split(separator: " ").first
                    .map(String.init) ?? ""
                let criteria = m.clashes.isEmpty
                    ? (m.rotated ? "rotated to avoid a clash"
                                 : "the commonest rotamer")
                    : "\(m.clashes.count) clash(es) remain"
                liveAnswer = .init(value: "\(m.from)\(number) → \(m.to)",
                                   criteria: criteria)
            }
        }
        // AFTER THE CARD, so the explanation is the newest problem of this
        // act rather than the utterance. See the note at the top of `run`.
        if case .notUnderstood(let text) = echo.problem,
           let why = EchoView.reason(for: text) {
            problem(why, head: "Not understood")
        }
        // The workspace holds the same statements as cards, which is what §3's
        // panel renders. Parsed from the echo's own canonical lines, so the
        // panel cannot show something the command layer did not run.
        for line in echo.lines {
            guard var parsed = try? Canon.parse(line) else { continue }
            // A `load` is already in, put there before it ran so it sits
            // ahead of the defaults it caused.
            if parsed.verb == .load, !loadedInThisRun.isEmpty { continue }
            // **WITH WHATEVER IT FROZE.** `Canon.parse` reads text and text
            // carries no bindings, so the card got the statement without
            // its `-> …` record while the journal kept it — and the cards
            // are what ⌘S writes. See `SceneEffect.bindings`.
            if case .effects(let applied) = card.body,
               let effect = applied.first(where: { $0.line == line }),
               !effect.bindings.isEmpty {
                parsed.bindings = effect.bindings
            }
            _ = script.append(parsed)
        }
        loadedInThisRun.removeAll()
        utterance = ""
        pending = nil
        contents.scriptStatementCount = scene.scene.statementCount
        // §1's invariant, checked where it is easiest to break: if a run ever
        // changed the scene without writing a line, the app should not quietly
        // carry on.
        assert(scene.invariantHolds,
               "a command changed the scene without writing a script line")
    }

    /// **A FRESH SESSION: every piece of state this view owns, back to the
    /// value it had at launch.**
    ///
    /// Marc, 2026-12-08: *"Add a 'reset' link to the left of the 'help'
    /// link which resets to the initial splash screen to start a fresh
    /// session."* The splash shows when `structure` is nil, so clearing
    /// the structure alone would put the doors back — and leave the new
    /// session holding the old one's script, selections, measurements,
    /// fetched panels, chat log and undo history. That is this project's
    /// named defect class wearing a different hat: a path that does some
    /// of what its name says.
    ///
    /// **SO IT IS ALL OF THEM, AND A TEST COUNTS THEM.** There are
    /// 77 here; `SessionResetTests` reads this file, lists every
    /// `@State` ShellView declares, and fails if one is not assigned
    /// below. Adding state to this view without deciding what a reset does
    /// to it is the way this comes undone, and that is the thing the test
    /// catches rather than any behaviour of today's fields.
    ///
    /// The values are not retyped from memory: each is the initializer on
    /// the declaration itself, so "back to launch" means what the
    /// declaration says and the two cannot drift apart silently.
    ///
    /// `ledger` goes too. Its own comment says *"every outbound request
    /// this session made or refused"* — it is the receipts panel for THIS
    /// session, not an audit log that outlives one, and a new session
    /// showing the last one's fetches would be wrong in the other
    /// direction.
    /// The three numbers `--resettest` reads. See the note at the top of
    /// `body`, which calls this.
    private func noteSessionForHarness() {
        FrameCounter.shared.sessionHasStructure = structure != nil
        FrameCounter.shared.sessionStatements = script.cards.count
        FrameCounter.shared.sessionCards = cards.count
    }

    func resetSession() {
        // An in-flight completion would otherwise land in the new session.
        completionTask?.cancel()
        workspace = .canvas
        contents = SessionContents()
        measurements = []
        ledger = EgressLedger()
        assertions = []
        derivedSites = []
        completions = []
        completionTask = nil
        currentModel = 1
        scene = JournalledScene()
        script = ScriptWorkspace()
        utterance = ""
        cards = []
        pending = nil
        structureName = nil
        ribbon = nil
        ribbonChain = "A"
        structure = nil
        pristine = nil
        structureRevision = 0
        interactionCache = InteractionCache()
        ligandIndex = 0
        ligandEntries = [:]
        ligandFailures = [:]
        ligandAsking = []
        paeMatrix = nil
        validation = nil
        matrixFailure = nil
        chatLog = []
        chatCounter = 0
        toolMode = .select
        selectionDetail = nil
        selectionName = nil
        rendererNotices = [:]
        problemDismissed = false
        liveAnswer = nil
        lastTally = nil
        actBegan = 0
        pointed = nil
        ribbonColours = []
        ribbonScale = nil
        bottomStrip = 0
        showScript = true
        showSequence = true
        marginFilter = nil
        loadedInThisRun = []
        redoStack = []
        lastMutation = nil
        seqWindow = nil
        seqWindowZoomed = false
        searchQuery = ""
        focusRestoreScript = true
        focusRestoreSequence = true
        focusMode = false
        spinAxis = nil
        structures = StructureSet()
        memberOrder = []
        alignments = [:]
        reResolved = []
        pendingMeasurement = nil
        volumeMap = nil
        // The fetched map's KIND and the in-flight flag go with it: a new
        // session that kept `fetchedMapKind` would decide it already had
        // the map the next `show the map` asks for, and show nothing.
        fetchedMapKind = nil
        mapFetchInFlight = false
        mapURL = nil
        mapSharpenB = 0
        mutationsApplied = false
        uniprotState = .pending
        uniprotResult = nil
        uniprotEntry = nil
        siftsMapping = nil
        pfamDomains = []
        klifsEntry = nil
        motifMap = [:]
        siteMap = [:]
        motifAnswers = []
        motifSource = nil
        defaultColourLine = nil
        replayBindings = [:]
        replayStatements = []
        pendingOpeningLook = nil
        deferringOpeningLook = false
        annotationRecords = [:]
    }

}

// MARK: - Chrome

// **THE TOOL RAIL AND THE WORKSPACE TABS ARE NOT HERE, and that is the
// ruling rather than an omission.**
//
// Marc, 2026-11-26: *"Remove the top menu and icons; let's do this to double
// down on making GAWP fully language-driven."* Four of the seven icons were
// sentences already and are in the Show menu; the three pointer MODES, which
// the language genuinely cannot say, have a Tool menu, and the workspaces a
// Workspace menu on ⌘1–⌘4. §2's rule that "⌘K is never the only route to a
// feature" survives the removal because the MENU BAR is that other route.
// The decision log's 2026-11-26 row is the full argument.
//
// **THE TWO VIEWS THEMSELVES ARE DELETED**, 2026-11-29, rather than kept
// where nothing can reach them. They sat here complete and uninstantiated
// for three days, with two tests asserting they are not placed in the
// window — which is to say the file contained 85 lines of chrome that could
// only be read as built-and-not-wired, this project's named defect class.
// Fable's end-to-end review read them exactly that way and filed them as a
// finding. Code nothing calls is not a feature in reserve; it is a claim the
// reader has to disprove. `Shell.Tool` and `ToolIcon` stay: the Tool menu
// uses the first and the icon set is §2's own.

/// **THE COMPLETION LIST, out of the corner and into the tray.**
///
/// It was part of `StatusOverlay`, drawn top-left — a list of answers as far
/// from the question being typed as the window allows. It sits directly
/// above the field now, which is where every other completion list anyone
/// has used sits.
///
/// Each row says where it came from, because "this is on your disk" and
/// "this exists somewhere on the internet" are different promises and
/// opening them costs different amounts.
struct CompletionList: View {
    /// Named rather than coloured: a user who cannot tell two blues apart
    /// still needs to know whether opening this costs a download.
    static func label(for source: AccessionSuggester.Source) -> String {
        switch source {
        case .bundled: "in the app"
        case .cached:  "downloaded"
        case .remote:  "RCSB"
        }
    }

    let completions: [AccessionSuggester.Suggestion]
    let theme: Theme
    var onAccept: (AccessionSuggester.Suggestion) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(completions, id: \.self) { hit in
                Button { onAccept(hit) } label: {
                    HStack(spacing: CGFloat(IconMetrics.gridUnit)) {
                        Text(hit.accession)
                            .font(.system(
                                size: CGFloat(TypeScale.size(.body)),
                                design: .monospaced))
                            .foregroundStyle(swiftUIColour(theme.text))
                        Spacer(minLength: 0)
                        Text(Self.label(for: hit.source))
                            .font(.system(size: CGFloat(
                                TypeScale.size(.secondary))))
                            .foregroundStyle(swiftUIColour(
                                theme.secondaryText))
                    }
                    .padding(.horizontal, CGFloat(IconMetrics.gridUnit) * 1.5)
                    .padding(.vertical, CGFloat(IconMetrics.gridUnit / 2))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, CGFloat(IconMetrics.gridUnit) / 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CommandBar: View {
    @Binding var utterance: String
    // `cards` AND `pending` WERE HERE TOO, and are the same defect as the
    // three closures below in a form the closure guard could not see: a
    // stored `let` accepted by the view and read nowhere in its body.
    //
    // `cards` survived the cards moving out to `StatusOverlay` and then the
    // overlay's deletion; `pending` survived the echo moving into the tray
    // on 2026-11-25, where `EchoView` draws it directly above this field.
    // Both were still being passed by the call site, which is what makes
    // this shape worth a guard rather than a tidy-up: the caller reads as
    // though the field shows the compiled echo, and it does not.
    //
    // Found by `WiringTests.noDeadData` on the run that added it — `cards`
    // was the one I wrote it for and `pending` came back with it.
    let workspace: Workspace
    let theme: Theme
    @FocusState.Binding var focused: Bool
    /// Return. Named for what the key means, not for one of the two things
    /// it may do: see `submitLine` for why it sometimes runs.
    let onCompile: () -> Void
    // `onRun`, `completions` and `onAccept` USED TO LIVE HERE and are gone.
    //
    // The cards, the echo and the completion list moved out to
    // `StatusOverlay` when the overlays went inside the panel; the
    // parameters stayed behind, accepted and never read. Harmless in itself,
    // and a trap: the next caller passes a real callback and reasonably
    // expects it to fire. `WiringTests` now fails on any view that accepts a
    // closure it never uses, which is the project's signature defect --
    // code reachable from one path and from nothing else.

    /// **The command layer itself: one field, one height, never moves.**
    ///
    /// §6 says the layer "never moves", which was true of its position and
    /// not of its size: the cards above the field grew it. The field is all
    /// that remains here, so the layer is exactly as tall with twenty cards
    /// as with none.
    var body: some View {
        // A `TextField` IS AN NSViewRepresentable TOO, and `ImageRenderer`
        // paints it as the same yellow-and-prohibition-sign placeholder as
        // the Metal canvas -- which is why the bottom strip was a yellow bar
        // in every chrome render. In a snapshot it is drawn as text: the
        // same string, the same font, the same colour, with no caret.
        Group {
            if let line = GAWPApp.snapshotUtterance {
                Text(line.isEmpty
                     ? CommandLayer.placeholder(for: workspace) : line)
                    // The same face as the live field below, or the snapshot
                    // stops being a picture of the app.
                    .font(.system(size: CGFloat(TypeScale.size(.body))))
                    .foregroundStyle(swiftUIColour(
                        line.isEmpty ? theme.secondaryText : theme.text))
                    .entryLine()
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField(CommandLayer.placeholder(for: workspace),
                          text: $utterance)
                    .textFieldStyle(.plain)
                    // **THE MARGIN'S PROPORTIONAL FACE, NOT A TERMINAL'S.**
                    //
                    // This was `design: .monospaced`, and the comment here
                    // justified it by saying "the script in the margin and
                    // the accession completions are all monospaced". THE
                    // MARGIN NEVER WAS. `MarginView`'s own header says why
                    // in as many words — "**A PROPORTIONAL FACE, NOT
                    // MONOSPACE.** Every other viewer sets its script in a
                    // terminal font, which says *this is a log* — the thing
                    // GAWP's grammar exists to deny" — so the sentence you
                    // typed and the same sentence in the margin were two
                    // different shapes, and a comment asserting they matched
                    // is how that survived every review of this file. A
                    // false justification is worse than none: it answers the
                    // question before anybody asks it.
                    //
                    // Fable's design review of 2026-11-28 caught the
                    // mismatch; Marc ruled the same day that the margin
                    // stays proportional and the fields follow it. The
                    // completions keep their monospace, because an accession
                    // is a code and not a sentence.
                    .font(.system(size: CGFloat(TypeScale.size(.body))))
                    .foregroundStyle(swiftUIColour(theme.text))
                    .focused($focused)
                    .entryLine()
                    .onSubmit(onCompile)
            }
        }
            .entryWell(theme)
            .background(GeometryReader { geo in
                Color.clear
                    .onAppear {
                        InteractionTest.commandField = geo.frame(in: .global)
                    }
                    .onChange(of: geo.frame(in: .global)) { _, f in
                        InteractionTest.commandField = f
                    }
            })
            // **ONE GLASS SURFACE, NOT TWO.**
            //
            // Marc, 2026-11-25: *"remove the outer beveled border from the
            // 'ask…' box"*. There were two. This view wrapped itself in
            // `.glassSurface(theme)` — radius 0, so a SQUARE pane — and the
            // call site wrapped the result again at the capsule's radius.
            // Liquid Glass draws a bevelled rim on every surface, so the
            // capsule carried two of them, one of which was the wrong shape.
            //
            // The caller's is the one that survives, because it is the one
            // that knows the capsule's radius and its width constraints.
            //
            // **AND THE PADDING IS GONE WITH IT.** It was this view's own 8
            // on top of the well's 12, which put the ask field's text at 20
            // from the rim while the find field's sat at 12 — two boxes in
            // one capsule at two different insets. The row above owns that
            // gap now, once, for both.
            // **THE CAPSULE OWNS THE SURFACE NOW.** This ended with
            // `.frame(maxWidth: .infinity)` and an opaque square
            // background, which painted a rectangle over the glass the
            // caller had just put behind it — the capsule was a capsule in
            // the layout and a rectangle on screen. The 720 was a second
            // copy of `Shell.capsuleMaxWidth` besides.
            .frame(maxWidth: .infinity)
    }

}

/// What the utterance compiled to, shown for review. Nothing has run yet.
struct EchoView: View {
    let echo: CommandLayer.Echo
    let theme: Theme
    let onRun: () -> Void

    var body: some View {
        // **THE PANEL SCALE, like the margin and the capsule.** 8 on all
        // four sides was the only padding any of these three shared, and
        // fable's review counted the rest as "wasted space, different
        // padding". 16 across and 12 down is the panel recipe; the rows
        // keep their 4 pt gap because a sequence row is a dense track and
        // not prose.
        VStack(alignment: .leading, spacing: Chrome.hair) {
            ForEach(Array(echo.lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    // The echo is the typed sentence read back, so it is set
                    // in the face the field types and the margin keeps. It
                    // sits directly under the field: a change of face across
                    // that 12 pt gap is read as a change of meaning.
                    .font(.system(size: CGFloat(TypeScale.size(.body))))
                    .foregroundStyle(swiftUIColour(theme.text))
                    .textSelection(.enabled)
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
        // **NO GLASS OF ITS OWN.** It had one while it floated in the
        // top-left corner. It is inside the command capsule now, and
        // Fable's rule is explicit: "do not stack glass on glass". The
        // capsule's single rim is the one the whole cluster shares, which
        // is also what the test counting them asserts.
    }

    /// **A REFUSAL THAT SAYS ONLY WHAT WAS TYPED IS NOT A REFUSAL.**
    ///
    /// `.notUnderstood` carries the UTTERANCE, because `CommandLayer.compile`
    /// reaches it through `try? Canon.parse` and the parser's error is
    /// thrown away at that `try?`. So the app echoed the line back and said
    /// nothing, while `gawp-cli` ran the same text and answered
    ///
    ///     "make" is not one of the 20 verbs (GRAMMAR.md §4).
    ///
    /// Typing ordinary English at the command bar is the likeliest way a
    /// user meets this, and it is the surface that explained least. The same
    /// shape was found by the parity sweep for VAGUE TERMS and fixed one
    /// layer down; this is the parse-failure half of it.
    ///
    /// Re-parsing to recover the message costs one parse of a line that
    /// already failed, and keeps the fix in the app rather than widening a
    /// shared type for it.
    static func describe(_ p: CommandLayer.Echo.Problem) -> String {
        switch p {
        case .notUnderstood(let s): Self.reason(for: s) ?? s
        case .question(let q): q
        case .refused(let r): r
        case .answered(let a): a
        }
    }

    /// Why that line did not parse, in the parser's own words.
    static func reason(for line: String) -> String? {
        do {
            _ = try Canon.parse(line)
            return nil          // it parses; something later refused it
        } catch {
            return "\(line) — \(error)"
        }
    }
}

// **`ResultCard` WAS HERE**, §6's "results are inspectable cards … never
// chat prose. Every factual claim carries a provenance chip."
//
// It drew a `CommandLayer.Card`: the title, the body's four cases, and the
// provenance chips. Its own comment records the last time it was caught
// dropping something -- the body cases were built and never drawn, found by
// taking a screenshot for the App Store and looking at the lower third of
// the window.
//
// It was drawn inside `StatusOverlay`, which Marc deleted on 2026-11-25, and
// was left behind composed by nothing. So §6's rule was being asserted by
// `AppSurfaceTests.resultsAreCards` against a view no user could reach, in
// the same breath as `GlassSurfaceTests` asserting that nothing constructed
// it -- one test requiring the declaration to exist and another requiring it
// never to be used. Deleted here on 2026-11-26 with the rest of that pattern.
//
// **WHERE §6's RULE LIVES NOW.** A result is the one line's `result` level:
// the value large with its criteria beside it, which is decision ②'s "the
// criteria are part of the result, not a tooltip". A frozen record keeps its
// mark there and nothing else wears it. The authored-with chip is drawn by
// `EchoView` on the echo it belongs to. None of it is prose and none of it
// is a panel.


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
    /// **SAMPLES PER IDLE FRAME, which was one.**
    ///
    /// `ExportSampling.liveTraced` is 256 and its comment described the
    /// result as "about four seconds of refinement after the camera
    /// stops, visibly improving throughout". Measured on 1ATP it was
    /// **3.70 s**, and since the denoiser gives up at eight samples,
    /// nearly all of it is raw Monte Carlo speckle in full view — which
    /// is what Marc reported twice as the structure shimmering after he
    /// stopped moving it.
    ///
    /// Eight samples a frame converges in about a second instead. The
    /// cost is a longer frame while idle, which nothing is waiting on; a
    /// drag goes back to one sample, because that frame has to land
    /// inside a display interval and a moving camera resets the
    /// accumulator regardless.
    static let idleTraceBatch = 8

    /// `--stress <atoms>`: synthetic geometry for a scale measurement.
    var stressAtoms: Int? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--stress"), i + 1 < args.count
        else { return nil }
        return Int(args[i + 1])
    }
    let structure: Structure?
    /// **BUMPED WHENEVER THE ATOMS CHANGE**, and what the viewport keys its
    /// geometry upload on. See `ShellView.structureRevision`: keying on the
    /// structure's id meant a mutation — same file, same id, different
    /// atoms — left the viewport showing the atoms it already had.
    var structureRevision = 0
    /// What the script currently asserts. **The viewport is a view OF the
    /// script**, which is the project's central claim — and it was not true:
    /// `hide water` updated `SceneState` and the image did not change, because
    /// nothing read the styles, colours or hidden set back out.
    let sceneState: SceneState
    /// The user's own frozen claims, drawn ON the molecule rather than only
    /// as a lane under it. Passed in because they are recorded by the shell,
    /// which owns the script, and drawn here, which owns the camera.
    /// Results to draw as dashed lines with their values. Empty until
    /// the user measures something.
    var measurements: [MeasureResult] = []
    var assertions: [AssertedAnnotation] = []
    /// **WHAT THE STRUCTURE SAYS ABOUT ITSELF, ON THE STRUCTURE.**
    ///
    /// Marc asked for this twice. The first time — *"add more onscreen
    /// annotations for motifs and annotated residues automatically when a
    /// structure loaded, all annotations should be interactive with the
    /// structure"* — it was built into the margin's list and the sequence
    /// panel's sites row, both of which are beside the figure rather than
    /// on it. The second time he was blunter: *"I am still not seeing
    /// these on the structure itself"*.
    ///
    /// `assertions` above are the user's OWN claims, from `annotate … as
    /// …`, and they have been drawn on the figure since layer ④ landed.
    /// These are the ones the file states about itself, and nothing drew
    /// them — a whole class of annotation that existed, was computed on
    /// every load, and never reached the one surface a reader is looking
    /// at.
    var sites: [DerivedAnnotation] = []
    /// Chrome; see `FileRequests.siteMarkersVisible`.
    var siteMarkersVisible = true
    /// How much of the bottom of the panel the floating strip occupies,
    /// MEASURED from the strip itself rather than recomputed here.
    var bottomInset: CGFloat = 0

    /// **AND HOW MUCH OF THE TRAILING EDGE THE MARGIN OCCUPIES.**
    ///
    /// The canvas is full bleed — it ignores the safe area, so it runs the
    /// whole width of the window UNDER the script margin, which is docked
    /// with `safeAreaInset`. Anything aligned `.trailing` is therefore laid
    /// out against the WINDOW's edge and drawn behind the margin's glass.
    ///
    /// **THE SCALE BAR HAS BEEN INVISIBLE SINCE THE MARGIN WAS DOCKED.**
    /// It takes `bottomInset` and nothing for the trailing edge, so §2's
    /// bar — the one piece of chrome whose entire job is to state a
    /// distance, and the subject of a long repair in `INTERFACE.md` for
    /// being wrong at every zoom but one — was being drawn underneath the
    /// script column. Two of today's screenshots have no scale bar in them
    /// and nobody noticed, because a missing thing looks like a thing you
    /// were not looking for. Found 2026-11-29 while placing the zoom
    /// control in the same corner and finding that it vanished too.
    ///
    /// Measured from the margin, like `bottomInset` is measured from the
    /// strip, rather than recomputed from `MarginView.width` — a second
    /// copy of a number is how the overlay and the panel come to disagree.
    var trailingInset: CGFloat = 0
    /// The axis the figure is turning about, or nil when it is still. Owned
    /// by the shell, which runs the script; applied here, which holds the
    /// camera.
    var spinAxis: SIMD3<Float>? = nil
    /// The current member's name, so the engine can tell "this one" from
    /// "one of the others" and so composition skips it.
    var structureName: String? = nil
    /// Every structure the script loaded, for cross-structure selection and
    /// for drawing the others over this one.
    var peers: StructureSet? = nil
    /// Load order: the first member is drawn and the rest composited over it.
    var memberOrder: [String] = []
    /// Alignments by member, which ride as instance transforms.
    var alignments: [String: StructureAlignment] = [:]
    let theme: Theme
    /// What the renderer said while drawing, handed up to the transcript.
    ///
    /// The app passed no `notify` to `SceneRenderer.build`, so it defaulted
    /// to `{ _ in }` and every renderer diagnostic was produced and dropped.
    /// The CLI prints all of them, which made the viewer the quieter of two
    /// programs whose whole claim is that they agree.
    var onRendererNotice: ([String]) -> Void = { _ in }
    /// A format the app cannot write, said on the app's own surface rather
    /// than in a modal. See the ⌘E handler for why this is not an `NSAlert`.
    var onExportRefused: (String) -> Void = { _ in }
    /// **NOT `= Engine()`.** See `Engine.shared()`: a default expression is
    /// re-evaluated on every initialisation of the view struct, and this one
    /// compiles Metal pipelines.
    @State private var engine: Engine? = Engine.shared()
    /// Drag and magnify report CUMULATIVE values, so each change has to be
    /// differenced against the last or the camera accelerates away.
    /// Submits a statement to the command layer, so a click in the viewport
    /// goes through exactly the route a typed statement does. A default of
    /// "do nothing" keeps every other call site working and makes a canvas
    /// that cannot write statements say so by construction.
    var onStatement: (String) -> Void = { _ in }
    /// **THE DRAG'S SENTENCE, SENT UP RATHER THAN WRITTEN HERE.**
    ///
    /// Not `onStatement`: that submits through the command layer, which
    /// APPENDS, and a drag's sentence replaces its predecessor. And not a
    /// direct mutation either — `sceneState` arrives here as a `let`,
    /// because "the viewport is a view OF the script" and a view that
    /// rewrites what it is a view of is the second route into the state that
    /// §1 forbids. So the viewport says what the camera is now and the
    /// shell, which owns the script, decides how to record it.
    var onCameraSentence: (String) -> Void = { _ in }
    /// **WHAT COLOUR THE FIGURE MADE EACH RESIDUE**, for the sequence row
    /// that doubles as its legend.
    ///
    /// Pushed from here because this is where the scene is applied, and
    /// pulled nowhere: the shell used to read
    /// `Engine.current?.scene?.ribbonResidueColours` — a static weak var,
    /// which SwiftUI does not observe. So the row re-read it only when some
    /// OTHER observed state happened to change, and `colour the protein by
    /// chain` left it showing the previous figure's colours. Marc:
    /// *"Figure colors is not toggling the sequence ruler colors"*.
    ///
    /// Empty means the figure has no ribbon colours, which is different
    /// from "not asked for": the row falls back to chemistry either way,
    /// and the distinction is why this is `[UInt8]` and not `[UInt8]?`.
    /// **WHICH RESIDUES A CLICK HAS OPENED**, as noun phrases. See
    /// `clickSelect`: the shell makes the script match this list, which is
    /// what makes the set of open residues a fact about the script rather
    /// than a second copy of it.
    var onOpenResidues: ([String]) -> Void = { _ in }
    var onRibbonColours: ([UInt8]) -> Void = { _ in }
    /// Pushed beside `onRibbonColours` from EVERY site that pushes those —
    /// there are three, and a fourth that clears them. Wiring one of them
    /// is how this codebase produces its commonest defect.
    var onRibbonScale: (Ramp?) -> Void = { _ in }
    /// Reports when a drag has returned to where the script put the camera,
    /// so the shell can take the sentence back out again. Separate from
    /// `onCameraSentence` because "no rotation" has no sentence to send.
    var onCameraReset: () -> Void = { }
    /// **A FRESH SESSION.** Marc, 2026-12-08: *"Add a 'reset' link to the
    /// left of the 'help' link which resets to the initial splash screen
    /// to start a fresh session."* The state it clears lives in
    /// `ShellView`, which owns the structure and the script; this view
    /// owns the link. See `ShellView.resetSession`.
    var onResetSession: () -> Void = { }
    /// Reports what the last selection RESOLVED to, which is the detail
    /// half of the one line's selection level.
    ///
    /// The subject is not taken from here. A click writes a `select`
    /// statement, so the script already holds the phrase, and the line reads
    /// it from there — this carries only the count the phrase does not
    /// state. It fed the glass inspector until that was deleted on
    /// 2026-11-25; the inspector had been modelled, tested five ways and
    /// made visible by nothing, and once the line existed its one remaining
    /// job was to say the same two facts in a second corner.
    var onSelection: (String?, String) -> Void = { _, _ in }
    /// **Which rail mode is active.**
    ///
    /// `select`, `lasso` and `measure` are declared modes whose
    /// `statement(subject:)` returns nil, because they change what a DRAG
    /// does rather than what the figure is. Nothing read this until
    /// 2026-11-22: the rail's only two references to the active tool set the
    /// button's own highlight colour, so clicking `lasso` highlighted the
    /// lasso button and changed nothing else.
    var tool: Shell.Tool = .select
    /// The density map the shell opened or fetched, if any.
    var map: VolumeMap?
    /// What the map IS, as a value `onChange` can compare. A `VolumeMap`
    /// is not `Equatable` and comparing a few million voxels every render
    /// would be absurd; the grid and σ identify it for this purpose.
    var mapSignature: String {
        guard let map else { return "none" }
        return "\(map.columns)x\(map.rows)x\(map.sections)@\(map.sigma)"
    }
    /// **THE LASSO IS SPENT BY DRAWING IT ONCE.**
    ///
    /// Marc, 2026-12-14: *"lasso should be active for one click and then
    /// revert to standard select"*. `toolMode` is the parent's `@State`
    /// and arrives here as a plain `let`, so the viewport cannot put it
    /// back itself — without this the lasso stayed armed and the next
    /// drag, which the hand means as a rotation, drew another loop.
    var onToolSpent: () -> Void = { }
    /// Reports a half-finished measurement upward, so the context bar can
    /// say so. A tool that silently waits for a second click is
    /// indistinguishable from one that ignored the first.
    var onMeasurePending: (String?) -> Void = { _ in }
    /// What the pointer is resting on in the figure, for the one line.
    var onPointed: ((label: String, evidence: String?)?) -> Void = { _ in }
    /// The first pick of a measurement, waiting for its partner.
    @State private var measureFrom: Int?
    /// The lasso's path, in view coordinates, while the drag is in progress.
    @State private var lasso: [CGPoint] = []
    /// The viewport's size in POINTS, which is the space a gesture reports
    /// in. `drawableSize` is in pixels and differs by the backing scale, so
    /// normalising a gesture by it would halve every coordinate on a Retina
    /// display — and be exactly right on a 1x one, which is the kind of bug
    /// that ships.
    @State private var viewSize: CGSize = .zero
    /// The figure's own appearance — ground, material, lighting.
    ///
    /// §7's default is white, and that is what `gawp-cli` writes. Held here
    /// so the viewport and ⌘E read one answer; two would be the raster and
    /// vector disagreement one layer up.
    let figureAppearance = FigureAppearance()
    /// Which dichromacy the VIEWPORT is simulating, if any — `STYLE.md` §9's
    /// toggle. A lens over the viewport, never a change to the figure.
    var colourVision: ColourVision?
    @ObservedObject private var requests = FileRequests.shared
    /// Residues the script asked to be labelled, resolved once per script
    /// change rather than once per frame.
    @State private var labelled: [Int] = []
    /// When the spin last advanced, so the rate is per SECOND and not per
    /// frame. See the note at the orbit call.
    @State private var lastSpinTick = Date().timeIntervalSinceReferenceDate
    @State private var lastDrag: CGSize = .zero
    @State private var lastMagnification: CGFloat = 1

    /// **THE ORIENTATION THE SCRIPT PUTS THE CAMERA AT.**
    ///
    /// A drag writes one sentence saying how far the view has turned FROM
    /// here, so this is the zero that sentence is measured against. nil
    /// until a structure is loaded and the script's camera statements have
    /// been applied; see `applyCamera`, which is the only place it is set.
    ///
    /// Why a baseline at all: the alternative is a sentence per drag
    /// increment, and a minute of orbiting would leave a script of two
    /// hundred `turn` lines that no reader could follow and no diff could
    /// show. One sentence is Marc's ruling of 2026-11-25; when it is
    /// written is his ruling of 2026-12-02, see `scheduleDragSentence`.
    @State private var cameraBaseline: simd_quatf?

    /// The angle the trailing drag sentence currently says, so it is
    /// rewritten only when it would actually change.
    ///
    /// A `DragGesture` delivers a change per frame, and each rewrite is a
    /// script mutation that the margin, the status line and the
    /// `onChange(of: script.count)` observers all react to. Rewriting at
    /// 120 Hz to say `0.3 degrees` instead of `0.2 degrees` is work nobody
    /// asked for; a tenth of a degree is also the resolution the sentence
    /// is written at, so below that there is nothing to say.
    @State private var dragSentenceAngle: Float?
    /// The trailing `turn` line as last written or last read back from the
    /// script, whole. The angle alone is not the sentence: two drags can end
    /// the same number of degrees from the baseline about different axes,
    /// and comparing angles left the second one unwritten.
    @State private var dragSentenceLine: String?
    /// The pending write for a pointer that has stopped with the button
    /// still down. See `scheduleDragSentence`.
    @State private var dragPauseWork: DispatchWorkItem?
    /// The zoom's own deferred write. See `scheduleZoomSentence`.
    @State private var zoomPauseWork: DispatchWorkItem?
    /// How long the pointer must rest before a held drag writes its
    /// sentence. A quarter of a second is longer than any gap between two
    /// events of a moving hand and shorter than the time it takes to look
    /// across at the margin.
    static let dragPause: TimeInterval = 0.25

    /// Holds the Metal objects that must outlive a redraw. `MetalLayerHost`
    /// owns the device, the three command queues and the ProMotion scheduler
    /// from task 2.1, so rebuilding it per frame would mean a new Metal device
    /// per frame.
    final class Engine {
        /// **THE MARGIN'S HOVER, WHICH IS NOT THE SELECTION.**
        ///
        /// Set while the pointer is over a script line, nil otherwise. It
        /// lives here rather than in `SceneState` precisely because it must
        /// NOT reach the script: `CommandLayer.selected` is `private(set)`
        /// and written only by the `select` verb, so a hover that borrowed
        /// it would rewrite the user's real selection and journal a line for
        /// every movement of the pointer.
        var previewing: String?

        /// The last scene and structure applied, so the hover can resolve a
        /// phrase without the view handing them over again.
        var lastScene: SceneState?
        var lastStructure: Structure?

        /// **THE `load` LINES THE VIEW WAS LAST FITTED TO.**
        ///
        /// Fitting the scene to the window was guarded only by "the script
        /// says nothing about the camera", which stays true for a whole
        /// session until someone drags — so it ran after EVERY statement,
        /// and every statement rebuilds. Hide something and the view
        /// silently zooms and recentres on what is left.
        ///
        /// **MEASURED, after I described the symptom wrongly.** I told Marc
        /// that clicking a residue nudged the figure, from reading this
        /// code. It does not: a residue's sticks sit inside the protein, so
        /// the fit lands on the same numbers and nothing moves. Two further
        /// guesses were also wrong — `show the water as spheres` and `show
        /// the protein as surface` move the fitted extent by 0.1 Å, because
        /// the protein dominates it.
        ///
        /// What does move is a statement that changes what is VISIBLE:
        /// `hide the protein` then `show residues 1 to 10 as sticks` took
        /// the camera from 139.77 to 132.73 with the target shifting 2.15 Å.
        /// That is the defect, and it is not the one I reported.
        ///
        /// Fitting belongs to a LOAD. The script is the state, so "a
        /// different thing is on screen" is exactly "the `load` lines
        /// changed" — which also covers opening a second structure, where
        /// refitting is wanted, and excludes every styling statement, where
        /// it is not.
        var framedFor: [String] = []

        /// **THE HOVER, APPLIED.** Writes the halo and nothing else: it
        /// deliberately does not touch the SELECTION, because the pointer
        /// crossing a line is not a selection and must not read like one.
        ///
        /// Nil restores whatever the script actually selected, so leaving
        /// the margin puts the figure back.
        @MainActor func previewHover(_ text: String?) {
            previewing = text
            // **WHAT IS BEING PREVIEWED, not how big the halo is.** A
            // check that counted halo atoms could not tell a hover from the
            // selection being restored underneath it: with the viewport's
            // hover removed entirely, `previewHover(nil)` put back the nine
            // atoms of the residue clicked two checks earlier and the count
            // was identical. Nil here means "nothing is being pointed at".
            InteractionTest.haloPreview = text
            guard let s = lastStructure, let scene = lastScene else { return }
            guard let key = text ?? scene.selected,
                  let sel = CanvasWorkspace.resolveKey(key, scene, s)
            else {
                geometry.write(selectedIndices: [Int]())
                InteractionTest.haloAtoms = 0
                return
            }
            var atoms: [Int] = []
            for i in 0..<s.atomCount where sel.contains(i) { atoms.append(i) }
            geometry.write(selectedIndices: atoms)
            InteractionTest.haloAtoms = atoms.count
        }

        /// **THE LIVE ENGINE, REACHED WITHOUT A VIEW PROPERTY, AND WHY.**
        ///
        /// The margin is in the shell and the engine is two views down, so
        /// the ordinary route is a parameter on `CanvasWorkspace`. That view
        /// **cannot take one**: eighteen modifiers chained onto one value is
        /// a single expression, and adding any stored property fails the
        /// build with "unable to type-check this expression in reasonable
        /// time", reported on an untouched neighbour. Thirteen blocks were
        /// lifted out of its body until it held nothing but names, and it
        /// still failed — the chain length is the limit, not the blocks.
        /// `INTERFACE.md` open item 9 carries the detail.
        ///
        /// So this is global mutable state, which is a real cost and is
        /// stated rather than hidden. It is bounded by GAWP being a
        /// single-window app (`INTERFACE.md` open item 2 defers multi-window
        /// past v1); the day a second window exists, this breaks and must
        /// become the parameter it should have been. `weak`, so a closed
        /// window's engine is not held alive by it.
        /// `nonisolated(unsafe)` because `apply(_:to:)` is called from a
        /// synchronous non-isolated context and marking it `@MainActor`
        /// cascades through half the file. Every write and read of this is
        /// on the main thread in practice — SwiftUI views and the engine
        /// both live there — and the unsafety is the compiler's inability to
        /// prove that, not a race anyone has seen.
        nonisolated(unsafe) static weak var current: Engine?

        /// **ONE ENGINE PER PROCESS, BUILT ONCE.**
        ///
        /// `@State private var engine: Engine? = Engine()` re-evaluates its
        /// default EVERY time SwiftUI initialises the view struct — which is
        /// every time an ancestor's body runs, so several times per
        /// statement, per hover and per resize. `@State` keeps the first
        /// value and throws the rest away, and `Engine.init` is not cheap:
        /// it builds an `ImpostorRenderer`, a `MetalLayerHost` with its
        /// device and three command queues, an `AccumulationPass` and a
        /// `SurfaceRaymarch`, each compiling its own Metal pipelines. The
        /// app was building and discarding a complete renderer to answer a
        /// keystroke. Found in fable's end-to-end review, 2026-11-29.
        ///
        /// STRONG, unlike `current`: this one is the owner. Bounded by the
        /// same single-window assumption stated above, and it fails the same
        /// way on the day there are two.
        nonisolated(unsafe) private static var made: Engine?

        /// The engine, built on the first ask and handed back after that.
        /// `nil` means Metal is unavailable, which stays `nil` rather than
        /// being retried per frame.
        nonisolated(unsafe) private static var tried = false
        static func shared() -> Engine? {
            if !tried {
                tried = true
                made = Engine()
            }
            return made
        }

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
        /// **THE GROUND THE SCRIPT STATED**, or nil when it never said.
        ///
        /// `colour the background in white` writes `SceneState.ground` so
        /// that "the app and the CLI cannot disagree about a figure's
        /// ground" — and the viewport read neither. It took
        /// `figureAppearance`, a `let` built once at startup and never
        /// updated, so the canvas was white whatever the script said and
        /// whatever the appearance was. Marc saw the second half of that as
        /// "the dark mode has a white canvas background".
        /// **THE GROUND THE SCRIPT STATES, and it must not depend on the
        /// engine existing when the statement runs.**
        ///
        /// This was a stored property written as
        /// `Engine.current?.statedGround = …`. `Engine.current` is set in
        /// `apply(_:to:)`, which needs a STRUCTURE, and `load` is
        /// asynchronous — so `colour the background in black` on the line
        /// after a `load` ran while `current` was still nil and the optional
        /// chain discarded the write without a word. Nothing re-adopted it
        /// when the structure arrived.
        ///
        /// The viewport hid it: its fallback is `theme.viewportGround`, so
        /// in dark mode the canvas was dark whether or not the script had
        /// been heard, and only the exported FILE showed the difference —
        /// white, for a figure that states black. A write that silently does
        /// nothing, behind a reader that cannot tell.
        ///
        /// Backed by one static, so the value survives the engine's absence
        /// and every reader sees the same answer. There is one canvas, which
        /// `Engine.current` already assumes.
        nonisolated(unsafe) static var stated: Colour?
        var statedGround: Colour? {
            get { Engine.stated }
            set { Engine.stated = newValue }
        }
        /// **THE GROUND THE ACCUMULATED PICTURE WAS TRACED AGAINST.**
        ///
        /// Marc, 2026-12-02: *"canvas not switch dark or light mode until I
        /// click on the screen"*.
        ///
        /// A settled traced figure is RE-PRESENTED, not re-traced:
        /// `presentTraced` resolves what is already in the accumulator and
        /// costs no sample. The ground is baked into those samples, so
        /// flipping the appearance repainted every panel in the window and
        /// left the canvas exactly as it was — until something reset the
        /// accumulator, and a click on the molecule does, which is why it
        /// looked like the canvas was waiting to be poked.
        ///
        /// The raster path never showed it: it clears with the ground every
        /// frame, so the old code was right for the renderer it was written
        /// for and silently wrong once tracing became the default.
        var tracedGround: Colour?
        /// The scale a property-coloured figure needs, if the scene has one.
        var legend: Legend?
        var camera: Camera
        /// **THE ORIENTED DEFAULT, kept so the script can be re-applied.**
        ///
        /// `Camera.orient` runs once on load and the script's camera
        /// statements compose onto it. Re-applying the script therefore has
        /// to start from here and not from wherever the camera now is, or
        /// `turn the view 90 degrees about y` turns ANOTHER ninety degrees
        /// every time the script changes — which is what a drag sentence
        /// would have done on the next keystroke.
        ///
        /// Only the ORIENTATION is restored from it. A pan moves `target`
        /// and a zoom changes `distance`, and neither has a sentence in the
        /// language yet, so neither is the script's to undo.
        var home: simd_quatf?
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
        /// **Tier C, live.** Built only when a script asks for shadows, and
        /// rebuilt when the scene changes — the acceleration structure is
        /// the geometry, so a stale one traces the previous figure.
        var tracer: RayTracedTierC?
        /// The scene the tracer's acceleration structure was built from, so
        /// a rebuild happens when the figure changes and not every frame.
        var tracedRevision: Int = -1

        /// **PICKING READS A BUFFER ONLY THE RASTERISER WRITES.**
        ///
        /// `pickLive` answers from `liveIDTexture`, filled as colour
        /// attachment 1 of the raster pass. A traced frame writes no such
        /// buffer, so a viewport that traces every frame leaves it stale and
        /// a click finds "no atom pixels at all" — which the gate reported
        /// the moment a traced figure stopped being painted over by the
        /// rasteriser. The old bug was keeping picking alive by accident:
        /// reverting to raster refreshed the ids as a side effect.
        ///
        /// So each settle draws ONE raster frame first, to leave a current
        /// id buffer behind, and traces from the next frame on. The camera
        /// does not move during a settle, so one is enough; without this
        /// flag `samples == 0` would re-trigger it forever and nothing would
        /// ever trace.
        var pickIDsStale = true

        /// Task 4.1's raymarcher. Built once; the field is re-uploaded only
        /// when the scene changes, never when contour or carve move.
        var surface: SurfaceRaymarch?
        var surfaceUniforms = SurfaceRaymarch.Uniforms()
        /// **The whole scene state, not the four fields the viewport draws.**
        ///
        /// Task 4b.5: a vector PDF needs `ribbonGeometry`, `ribbonStyle`,
        /// `ribbonOptions`, `surfaceMesh` and `surfaceField` — the fields
        /// `SceneGPUState` carries precisely so an exporter does not rebuild
        /// and disagree with the screen. `apply` copied four fields out and
        /// dropped the rest, so the app could not have written a PDF even
        /// with a writer in front of it.
        var scene: SceneGPUState?
        /// **The density map, if one has been opened.**
        ///
        /// `SceneRenderer.build` has taken a `map:` parameter since Phase 4
        /// and the app passed nil, so the rail's `map` tool emitted `show the
        /// map` with nothing to show and the whole crystallographic half of
        /// the language was inert. Opening one was the only missing piece.
        var map: VolumeMap?

        func apply(_ state: SceneState, to s: Structure, map: VolumeMap?) {
            self.map = map
            apply(state, to: s)
        }

        /// **WHAT THE FIGURE IS, WITHOUT WHERE IT IS SEEN FROM.**
        ///
        /// The script minus its trailing run of `turn`, `pan` and `zoom`
        /// lines, which is the run a gesture rewrites
        /// (`SceneState.replaceTrailingCamera`). Two scripts that agree on
        /// this describe the same geometry, colours and styles and differ
        /// only in the camera.
        static func figureLines(_ script: [String]) -> [String] {
            var lines = script
            while let last = lines.last, let st = try? Canon.parse(last),
                  st.verb == .turn || st.verb == .pan || st.verb == .zoom {
                lines.removeLast()
            }
            return lines
        }
        private var figureSeenAt: Int?
        private var figureSeen: [String]?
        private var figureDiffered = true

        /// **WHETHER THIS REVISION CHANGED THE FIGURE OR ONLY THE CAMERA.**
        ///
        /// A drag rewrites one `turn the view …` sentence as it goes, and
        /// each rewrite is a new `SceneState.revision`. The canvas answered
        /// every revision by rebuilding the whole scene: `SceneRenderer        /// .build` re-meshing the ribbons, the tracer's acceleration
        /// structure thrown away and rebuilt, the selection re-resolved,
        /// the labels recomputed and one raster frame drawn for picking.
        /// Measured with `--dragtest 8` on 1UBQ, 660 atoms: 80 scene
        /// rebuilds and 79 tracer rebuilds in 8 seconds, 10 frames a second
        /// against the display's 60, and 3 frames of 82 traced. That is
        /// what "it does not trace while I rotate, and it is jerky" was.
        ///
        /// None of that work depends on the camera. So a revision whose
        /// figure lines are the ones already built is the camera talking
        /// about itself, and the observers skip the rebuild.
        ///
        /// Compared as TEXT and not through a second counter on purpose:
        /// `apply` is the only way into a scene, so the lines are the state,
        /// and a counter would have to be kept in step with every mutation
        /// and with a scene rebuilt from its cards after an undo.
        ///
        /// Memoised per revision because two observers ask and the second
        /// must hear the first's answer, not "nothing changed since the
        /// first asked".
        func figureChanged(_ state: SceneState) -> Bool {
            if figureSeenAt == state.revision { return figureDiffered }
            let lines = Self.figureLines(state.script)
            figureDiffered = lines != figureSeen
            figureSeen = lines
            figureSeenAt = state.revision
            return figureDiffered
        }

        /// The camera the last frame was drawn from.
        private var drawnCamera: Camera?

        /// **A MOVED CAMERA DISCARDS WHAT WAS ACCUMULATED, once per FRAME.**
        ///
        /// Averaging across a camera move blends two views into a picture of
        /// neither. The reset used to ride on whoever moved the camera: the
        /// spin did it per frame, `beginInteraction` once at the start of a
        /// gesture, and the rest of a drag was covered only by accident,
        /// by the scene rebuild each drag sentence set off. With that
        /// rebuild gone a drag would have smeared every view it passed
        /// through into one running mean.
        ///
        /// So the frame asks the question itself, whatever moved the camera:
        /// a drag, a pan, a pinch, the wheel, a spin or a typed sentence.
        /// The id buffer is stale for the same reason and is marked so.
        /// Returns whether the camera moved since the last frame.
        /// When the camera last changed. **"Has it been still a while"
        /// is a different question from "did it move this frame",** and
        /// only the first one distinguishes an idle viewport from a drag:
        /// at 60 Hz with 176 gesture events over 110 frames, plenty of
        /// dragged frames carry no new camera at all. Batching on the
        /// per-frame answer put an 83 ms frame in the middle of a
        /// gesture, twice.
        var lastCameraMove: CFTimeInterval = 0

        /// **THE VIEW THE SCREEN IS ACTUALLY SHOWING.**
        ///
        /// Not the current camera, and not the last camera traced: the one
        /// belonging to the last frame that was PRESENTED. The grain floor
        /// in `RefinementSteps` withholds frames that are worse than what
        /// is on screen, and that is only sound while what is on screen is
        /// of this view. In build 66 nothing tracked that, so a drag — which
        /// resets the accumulator every frame, putting every frame under the
        /// floor — showed nothing at all.
        var lastShownCamera: Camera?

        func cameraMovedSinceLastFrame() -> Bool {
            guard drawnCamera != camera else { return false }
            drawnCamera = camera
            lastCameraMove = CACurrentMediaTime()
            accumulation?.reset()
            pickIDsStale = true
            return true
        }

        /// Long enough that no pause between two gesture events counts as
        /// idle. A quarter second is about fifteen display intervals.
        static let stillBeforeBatching: CFTimeInterval = 0.25

        /// Whether the viewport has been untouched long enough to spend a
        /// long frame refining.
        var hasBeenStill: Bool {
            CACurrentMediaTime() - lastCameraMove > Self.stillBeforeBatching
        }

        /// **THE BATCH GROWS WITH HOW LONG THE HAND HAS BEEN OFF.**
        ///
        /// A batch is committed before the next gesture event can arrive,
        /// so whatever size it is, that is the hitch a resumed drag
        /// inherits. Jumping straight to eight put a 67 ms frame at the
        /// START of every drag — the viewport had been still, so the
        /// expensive frame was already in flight when the hand moved.
        ///
        /// Ramping bounds it by the thing it should be bounded by: how
        /// likely the user is to move again. A quarter second after
        /// stopping, two samples; a second after, the full batch. Someone
        /// who resumes quickly loses 17 ms, not 67.
        func traceBatch(limit: Int) -> Int {
            let still = CACurrentMediaTime() - lastCameraMove
            // **THE BATCH IS THE HITCH.** A command buffer is committed
            // before the hand can arrive, so `beginInteraction` cannot
            // recall it: whatever size is in flight is what a resumed
            // drag waits for. Eight samples measured 66 ms, which took a
            // drag from 60.0 fps to 55.4.
            //
            // Two samples is about 20 ms — one display interval, below
            // noticing — and it holds for the whole window in which
            // somebody might plausibly grab the figure again. After two
            // seconds of stillness they have stopped, and the rest of the
            // convergence can go at full width.
            //
            // **AND THE SIZE IS A TIME, NOT A COUNT.**
            //
            // Marc, of build 69: *"still flickers and jumps after rotation
            // stops"*. Two samples is "about 20 ms" on 1UBQ and nothing of
            // the kind on a spike trimer, where one sample is 31 ms: two
            // measured 65 ms at the release, and eight after two seconds
            // would be a quarter of a second in which the picture does not
            // move at all. The comment above says the batch is the hitch
            // and then sizes it by a number that cannot know.
            //
            // `recentCostPerSample` is what the last thirty frames actually
            // cost, divided by what each carried. A frame is allowed two
            // display intervals while somebody might still grab the figure,
            // and four once they have plainly stopped — so a small molecule
            // still batches eight and converges as fast as it ever did, and
            // a large one batches one and keeps moving.
            let perSample = FrameCounter.costPerSample
            func affordable(_ budget: Double) -> Int {
                guard perSample > 0.1 else { return limit }
                return max(1, Int(budget / perSample))
            }
            switch still {
            case ..<Self.stillBeforeBatching: return 1
            case ..<2.0: return min(2, limit, affordable(33))
            default: return min(limit, affordable(66))
            }
        }

        /// The user is interacting: tier A, at full resolution.
        func beginInteraction() {
            // **THE GESTURE COUNTS AS A CAMERA MOVE, before the camera
            // has moved.**
            //
            // A drag's FIRST frame arrives before any new camera, so a
            // stillness gate still reads "idle" and commits a full batch
            // — one 83 ms frame at the start of every drag, which cost
            // five frames and took 60.0 fps to 55.0. Measured both ways.
            // Marking the move here means the hand touching the mouse is
            // what ends the idle, which is what idle meant all along.
            lastCameraMove = CACurrentMediaTime()
            guard scheduler.tier != .interactive else { return }
            scheduler.beginInteraction()
            // Discarded, not paused: averaging across a camera move blends two
            // different views into an image of neither.
            accumulation?.reset()
            // **A DRAG KEEPS FULL RESOLUTION, TRACED OR NOT.**
            //
            // §2 drops to 0.7× while dragging, which was written for a
            // rastered drag: fewer pixels, and the upscale hides under a
            // rasteriser's own hard edges. A TRACED drag upscales a
            // one-sample denoised image, and every silhouette stair-steps —
            // Marc's "not very smooth". The denoiser cannot help: aliasing
            // is missing resolution, not noise.
            //
            // Traced drags were exempted on 2026-11-30 and a budget decided
            // the rest. Marc, 2026-12-02: *"Use full sharpened resolution
            // while turning"* — so the exemption becomes the rule and the
            // budget goes with the notice that reported it. A rastered drag
            // is the cheap case in any event: the drop was there to protect
            // the traced one, which is now the figure's default.
            //
            // **AND IT IS ONE SCALE FROM BEGINNING TO END.** Every change
            // reallocates the tracer's float targets and throws away the
            // history a moving frame is smoothed with, which is visible as
            // the figure changing sharpness under the hand. `--dragtest`
            // fails on any change at all now, rather than on the second.
            host.resolutionScale =
                CGFloat(RenderTier.interactive.resolutionScale)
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
            // A new settle: the camera has moved, so the id buffer behind
            // the last one describes a view that is gone.
            pickIDsStale = true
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
        /// **TURN AN ALREADY-LOADED STRUCTURE THE RIGHT WAY UP.**
        ///
        /// Marc, 2026-12-03: a kinase should load N-lobe up, a GPCR with
        /// its TM helices vertical. The assignment that says which end is
        /// which comes from KLIFS or GPCRdb over the network, a second or
        /// two after the structure is already on screen — so the load
        /// cannot know, and this runs when the answer lands.
        ///
        /// `home` moves with it. That is the zero the script's camera
        /// statements compose onto: leaving it behind would make
        /// `turn the view 90 degrees about y` mean something different
        /// before and after the lookup returned, which is the kind of
        /// difference nobody would think to look for.
        ///
        /// **A CAMERA THE USER HAS MOVED IS LEFT ALONE.** Turning the
        /// molecule under somebody who is already looking at it would be
        /// worse than loading it sideways; `moved` says whether any
        /// camera statement or drag has happened since the load.
        /// **FIT INTO THE PART OF THE VIEWPORT NOBODY IS STANDING IN
        /// FRONT OF.**
        ///
        /// The drawable is the whole window; the margin and the bottom
        /// strip sit OVER it. `ChromeInsets` already tells the camera
        /// how much they hide — but as a `viewportShift`, which moves
        /// the picture's centre and does not scale it. So a figure
        /// framed to the full drawable is centred correctly and then
        /// partly covered, and a tall one hangs off the top.
        ///
        /// 6CM4 made it obvious: upright, its half-height is 43 Å inside
        /// a 45.6 Å half-view — it fits, and it was still clipped,
        /// because a fifth of the viewport is the sequence ruler.
        ///
        /// Both callers go through here so the load and the re-orient
        /// cannot frame differently.
        /// How much of the viewport the chrome covers, in points, kept
        /// here because `ChromeInsets` is main-actor and this is not.
        /// Written by `ChromeInsets.apply`, beside the `viewportShift`
        /// it already sets from the same two numbers.
        var chromeTrailing: CGFloat = 0
        var chromeBottom: CGFloat = 0

        /// **THE VISIBLE BOX, FOR EVERY FRAMING AND NOT JUST THE LOAD.**
        ///
        /// `fitVisible` computed these two numbers inline and `look at`
        /// never saw them, so an explicit camera statement framed to the
        /// whole drawable and the chrome covered what it left over. They
        /// are one computation now, read by `fitVisible` below and by
        /// `applyCamera`, so the load and a `look at` cannot frame
        /// differently again.
        var visibleFrame: (aspect: Float, padding: Float) {
            let size = host.pointSize
            let w = max(size.width, 1), h = max(size.height, 1)
            // The fraction of each axis that is actually visible. Floored
            // so a mid-layout measurement cannot divide by nothing.
            let visW = max(0.25, (w - chromeTrailing) / w)
            let visH = max(0.25, (h - chromeBottom) / h)
            // `frame`'s own 6% becomes 1.06/visH: the fit it computes
            // against the full drawable, enlarged to sit inside the part
            // of it that is not behind the chrome.
            return (Float((w * visW) / (h * visH)), Float(1.06 / visH) - 1)
        }

        func fitVisible(_ atoms: [SIMD4<Float>]) {
            // **AND THE DRAWN FURNITURE, which is not an atom.**
            //
            // Every caller builds its sphere list straight from
            // `renderAttributes`, so the cell box — correct geometry, on
            // screen, in the figure — was outside every frame the live
            // window chose, and ran off all four edges. Photographed in
            // the real window twice: once to find it, once to believe the
            // fix, because the same fix applied to the CLI and to the two
            // offscreen paths had changed nothing here. Those read
            // `SceneGPUState.framingPoints`; this builds its own list and
            // is the third path that frames the same picture.
            //
            // Extent only. `orient` above keeps reading the atoms: a cell
            // is axis-aligned, and orienting on it would spin the molecule
            // to suit the crystal rather than the reader.
            var spheres = atoms
            if lastScene?.unitCellShown == true,
               let cell = lastStructure?.cell {
                spheres.append(contentsOf: cell.corners.map {
                    SIMD4($0.x, $0.y, $0.z, 0)
                })
            }
            let box = visibleFrame
            // **THE EXTRA ROOM GOES IN AS PADDING**, so `frame` computes
            // the near and far planes from the span it actually used.
            //
            // The first version scaled `distance` afterwards and then
            // nudged the planes by hand. That put `nearPlane` on its 0.01
            // floor with a far plane a molecule's width beyond where it
            // belonged, and the traced path's ground came back a washed
            // out 0.74 in luma instead of the appearance's own colour —
            // so the canvas stopped following the light/dark switch. The
            // interaction harness caught it; nothing else would have,
            // because the camera's own numbers all looked reasonable.
            //
            camera.frame(points: spheres, aspect: box.aspect,
                         padding: box.padding, fit: .sphereAboutPivot)
        }

        func reorient(_ s: Structure) {
            // **A VIEW THE USER HAS TURNED IS LEFT ALONE.** Turning the
            // molecule under somebody already looking at it would be
            // worse than loading it sideways. `home` is the orientation
            // the load set, so the two differ exactly when the view has
            // been turned since.
            guard camera.orientation == home,
                  let up = LoadOrientation.upDirection(s) else { return }
            // The SAME points the load used — `renderAttributes`, not
            // every atom in the file — so re-orienting cannot frame a
            // different molecule from the one on screen.
            let attrs = s.renderAttributes()
            guard attrs.atomCount > 0 else { return }
            var points: [SIMD3<Float>] = []
            var spheres: [SIMD4<Float>] = []
            points.reserveCapacity(attrs.atomCount)
            spheres.reserveCapacity(attrs.atomCount)
            for i in 0..<attrs.atomCount {
                let v = attrs.positionRadius[i]
                points.append(SIMD3(v.x, v.y, v.z))
                spheres.append(SIMD4(v.x, v.y, v.z, v.radius))
            }
            camera.orient(points, up: up)
            home = camera.orientation
            fitVisible(spheres)
        }

        /// **BACK TO WHAT THE ENGINE HELD AT LAUNCH, which `show` is the
        /// only thing that ever undid.**
        ///
        /// Marc's `reset` link, 2026-12-08, clears `structure`, and the
        /// splash comes back because the splash is drawn when there is no
        /// structure. Photographed, the ubiquitin cartoon was **still on
        /// the canvas behind the doors**: the engine was never told, so it
        /// kept its geometry, its scene and its last presented frame.
        /// Every number the harness could read said the session was empty
        /// and the picture said otherwise — the splash printed over a
        /// molecule, which is the exact complaint the store screenshot
        /// raised about the splash in the first place.
        ///
        /// Nothing had ever taken this path: `structure` had no route
        /// back to nil before the link existed, so the `if let structure`
        /// that rebuilds the figure needed no `else` and did not have one.
        ///
        /// The empty `GPUGeometry` is the same one `init` makes, and for
        /// the reason written there: an empty viewport is loud by
        /// absence, and a stale figure is the most plausible wrong answer
        /// a viewer can give.
        func forget() {
            guard let g = try? GPUGeometry(device: renderer.device,
                                           atomCount: 0) else { return }
            geometry = g
            bonds = nil
            ribbon = nil
            instances = nil
            scene = nil
            legend = nil
            tracer = nil
            tracedGround = nil
            lastScene = nil
            lastStructure = nil
            previewing = nil
            framedFor = []
            tracedRevision = -1
            pickIDsStale = true
            var cam = Camera(isOrthographic: true)
            cam.frame(centre: .zero, radius: 10)
            camera = cam
            home = nil
            accumulation?.reset()
            scheduler.settle()
        }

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
            // THE SCREEN EXTENTS, not a bounding sphere and not the box.
            //
            // The box diagonal over-pads anything non-cubic; the bounding
            // sphere does too, and worst of all right after `orient`, which
            // turns the molecule broadside by construction. Fitting what the
            // camera actually covers is the third and last version of this.
            // Each atom's own radius is part of the extent, or a
            // space-filling model is sliced off at the edges.
            _ = (lo, hi)
            var points: [SIMD3<Float>] = []
            var spheres: [SIMD4<Float>] = []
            points.reserveCapacity(attrs.atomCount)
            spheres.reserveCapacity(attrs.atomCount)
            for v in attrs.positionRadius {
                points.append(SIMD3(v.x, v.y, v.z))
                spheres.append(SIMD4(v.x, v.y, v.z, v.radius))
            }
            // ORIENTED ON LOAD, and only on load.
            //
            // `Camera.orient` was called from the one-shot `render` command
            // and nowhere else, so a structure opened in the app sat at
            // whatever orientation it was deposited in — 1BNA facing the
            // camera down its own helix axis.
            //
            // On LOAD and not on every `apply`: re-ORIENTING on each
            // statement would recompute the principal axes and snap the view
            // somewhere the user never asked for.
            //
            // **THE EXEMPTION THIS COMMENT USED TO CLAIM IS GONE.** It said
            // §1 "exempts the camera from 'no state change without a script
            // line' precisely because orbiting does not change the figure".
            // That was wrong, and measuring it is what showed it: for a
            // binding-site figure the orientation IS the figure, and a
            // script that did not record it could not regenerate the
            // picture it claims to. Marc ruled on 2026-11-25 that a drag
            // writes one `turn the view …` sentence, replaced as the drag
            // continues. So the script now says the orientation, `home` is
            // the zero it is said relative to, and `applyCamera` restores
            // `home` before re-applying the script.
            //
            // **AND SINCE 2026-11-26, SO DO A PAN AND A ZOOM.** They were
            // exempt, and this comment said so rather than papering over
            // it: "a figure's centring and scale still do not travel in its
            // script". `pan the view to X Y Z` and `zoom the view to N
            // angstroms` close that, on Marc's instruction. Both are
            // absolute, like the net angle above, so replaying a script
            // lands exactly where the author left the camera.
            // **BIOLOGY FIRST, THEN SHAPE.** `LoadOrientation` answers
            // only when KLIFS or GPCRdb has said which end is which, and
            // is nil for everything else — so this is the shape-only
            // orientation for every structure but a kinase or a GPCR.
            //
            // It is nil HERE for those too, because the assignment
            // arrives from the network a second or two after the load.
            // `reorient()` runs it again when it lands; this call is what
            // makes a structure that already carries motifs — a reload,
            // or a session restored — come up the right way round
            // without waiting for anything.
            camera.orient(points, up: LoadOrientation.upDirection(s))
            // The zero the script's camera statements compose onto, and the
            // orientation `applyCamera` restores before re-applying them.
            home = camera.orientation
            // **THE VISIBLE PART OF THE VIEWPORT**, not the drawable:
            // the margin and the sequence ruler sit over it and hide
            // about a fifth of the height. Framing to the drawable put
            // the figure under them.
            //
            // This read 4:3 with a note that a wider window "frames
            // slightly small rather than clipping, and that is the right
            // way round to be wrong" — true about the aspect, and it
            // said nothing about the chrome, which clips.
            fitVisible(spheres)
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
        /// WHAT THE RENDERER SAID, which the app used to throw away.
        ///
        /// `SceneRenderer.build` takes a `notify` and the app passed none, so
        /// it defaulted to `{ _ in }`: every diagnostic the renderer produces
        /// — a carve that names nothing, a surface drawn in one colour when
        /// the legend offers three — was generated and discarded. The CLI
        /// prints all of them. The viewer whose claim is that it agrees with
        /// the CLI was silently the quieter of the two.
        ///
        /// Drained by the caller after each apply, rather than pushed, so the
        /// engine needs no opinion about SwiftUI state.
        private(set) var notices: [String] = []

        func drainNotices() -> [String] {
            defer { notices.removeAll() }
            return notices
        }

        /// Builds or reuses the live tracer's acceleration structure.
        ///
        /// Returns false when this device cannot trace, or when the figure
        /// asks for something tier C will not draw — a surface, say. The
        /// caller then falls back to raster, which is the honest outcome:
        /// §2's budget is a ceiling on the frame, not a promise that every
        /// figure can be traced.
        ///
        /// REBUILT ONLY WHEN THE SCENE CHANGES. An acceleration structure is
        /// a build over every primitive; doing it per frame would turn a
        /// refinement into a stall, and doing it never would trace the
        /// previous figure.
        /// Said once, not once a frame: see `prepareTracer`.
        var shadowsRefused = false
        /// Said once, like `shadowsRefused`: this is read every frame.
        var surfaceRefused = false
        /// Said once, for the two returns that fire when the TRACER will
        /// not build rather than when the figure asks for something it
        /// cannot draw. See `prepareTracer`.
        var tracerRefused = false
        /// What `prepareTracer` last said it could not trace, so a figure
        /// that changes what is in the way is told again and one that does
        /// not is told once.
        var obstaclesSaid: String?

        /// **WHY THIS FIGURE CANNOT BE TRACED, or nil when it can — and
        /// the place the refusal is SAID.**
        ///
        /// Extracted 2026-12-16, because the rule existed twice and only
        /// one copy could speak. `prepareTracer` owned every message; the
        /// draw loop's `wantsTracing` was a six-term conjunction
        /// re-implementing the same conditions in order to pick a settle
        /// target, and it GATED the call to `prepareTracer`. So the moment
        /// a figure genuinely could not be traced, the one function that
        /// would have explained it was not called at all.
        ///
        /// Measured on 1HHO, which opens with `show the protein as cartoon
        /// with shadows` like every structure does: 0 of 160 frames traced,
        /// `decorations: the protein=shadows`, and not one word anywhere
        /// about it — not in the margin, not in the frame report, not in
        /// the script. The CLI, running the same four lines, prints a
        /// paragraph naming the cause: the figure has two copies of the
        /// structure and tier C does not draw an assembly.
        ///
        /// This is the repository's own commonest shape — one rule written
        /// twice, and the copy with no message winning — so the fix is the
        /// usual one: the rule lives here, both callers ask it, and nothing
        /// decides "can this be traced" anywhere else.
        ///
        /// Said once each, through the flags below, because the draw loop
        /// reads this every frame.
        func whyNotTraced(scene state: SceneState,
                          state built: SceneGPUState?) -> String? {
            guard renderer.device.supportsRaytracing else {
                let why = "this GPU has no ray tracing, so `with shadows` "
                    + "cannot be drawn and the figure is rastered"
                if !shadowsRefused {
                    shadowsRefused = true
                    notices.append("shadows   NOT DRAWN — \(why)")
                }
                FrameCounter.traceRefusal = why
                return why
            }
            guard let built else { return nil }
            let refused = TracedFigure.untraceable(state, state: built)
            if !refused.isEmpty {
                let why = "tier C does not draw "
                    + ResiduePhrase.listed(refused) + ", "
                    + TracedFigure.untraceableReason(state, state: built)
                if !surfaceRefused {
                    surfaceRefused = true
                    notices.append("shadows   NOT TRACED — \(why). The "
                                   + "figure is rastered and the script "
                                   + "still states `with shadows`.")
                }
                FrameCounter.traceRefusal = why
                return why
            }
            var blocked = TracedFigure.obstacles(state, state: built)
            if !composed.isEmpty { blocked.append("more than one structure") }
            if selfInstances != nil { blocked.append("an aligned structure") }
            if !blocked.isEmpty {
                let said = blocked.joined(separator: ", and ")
                let why = "this figure has " + said
                    + ", which tier C does not draw"
                if obstaclesSaid != said {
                    obstaclesSaid = said
                    notices.append("shadows   NOT TRACED — \(why), so it "
                                   + "is rastered. The script still states "
                                   + "`with shadows`.")
                }
                FrameCounter.traceRefusal = why
                return why
            }
            obstaclesSaid = nil
            return nil
        }

        func prepareTracer(scene state: SceneState,
                           state built: SceneGPUState) -> Bool {
            // **A GPU THAT CANNOT TRACE SAYS SO.**
            //
            // Every structure now opens with `with shadows` in its script
            // (Marc, 2026-11-29), so on a Mac without ray tracing the script
            // would state a look the figure does not have and nothing would
            // mention it — R2's plausible wrong answer, arriving by default
            // on every load rather than when somebody asked for something
            // exotic. The export path has said this since it was written;
            // the viewport said nothing.
            //
            // ONCE. This is called from the draw loop, so an unguarded
            // notice would be sixty identical lines a second.
            // **THE RULE AND ITS MESSAGE LIVE IN `whyNotTraced`**, which
            // the draw loop also asks before it decides a settle target.
            // They were two copies of the same conditions and only this one
            // could speak; see that function for what that cost on 1HHO.
            guard whyNotTraced(scene: state, state: built) == nil else {
                return false
            }
            if tracedRevision == 1, tracer != nil { return true }
            // **THE TWO SILENT RETURNS, WHICH WERE THE ONLY SILENT ONES
            // LEFT ON THIS PATH.**
            //
            // Every refusal above says why — no ray tracing on the GPU, a
            // style tier C will not draw, an assembly it cannot transform.
            // These two did not, and they are the ones that fire when the
            // TRACER ITSELF will not build: a pipeline that fails to
            // compile, or an acceleration structure that comes back empty.
            // The figure then rasters and the script still says `with
            // shadows`, which is R2's plausible wrong answer with nothing
            // anywhere to contradict it.
            //
            // Found 2026-12-16 by the frame report's own third branch —
            // *"0 of 153 frames traced, and nothing recorded a reason"* —
            // written that morning for exactly this shape, and firing on
            // 1HHO within the hour.
            guard let t = try? RayTracedTierC(device: renderer.device) else {
                tracedRevision = 0
                if !tracerRefused {
                    tracerRefused = true
                    let why = "the tier C tracer would not build on this "
                        + "device, so the figure is rastered. The script "
                        + "still states `with shadows`."
                    notices.append("shadows   NOT TRACED — \(why)")
                    FrameCounter.traceRefusal =
                        "the tier C tracer would not build on this device"
                }
                return false
            }
            // THE EXPORT'S OWN GATHER, not a copy of it: spheres, palette,
            // ribbon and bonds, in `RayTracedTierC.build(from:)`. The copy
            // that lived here traced no bonds, and neither did the
            // export's.
            let traced = try? t.build(from: built)
            guard let traced,
                  traced.atoms > 0 || traced.triangles >= 1
                    || traced.bonds > 0 else {
                tracedRevision = 0
                if !tracerRefused {
                    tracerRefused = true
                    // The two cases are different and the distinction is
                    // the whole diagnostic: a throw is a build that
                    // failed, an empty result is a build that succeeded
                    // and found nothing to trace.
                    let why = traced == nil
                        ? "building the tier C acceleration structure "
                            + "failed for this figure"
                        : "the tier C acceleration structure came back "
                            + "empty — no atoms, triangles or bonds "
                            + "reached it"
                    notices.append("shadows   NOT TRACED — \(why), so the "
                                   + "figure is rastered. The script still "
                                   + "states `with shadows`.")
                    FrameCounter.traceRefusal = why
                }
                return false
            }
            tracer = t
            tracedRevision = 1
            FrameCounter.tracerBuilds += 1
            return true
        }

        /// Every structure the script loaded, for cross-structure phrases
        /// and for composition. Set by the shell, which owns the script.
        var peers: StructureSet?
        /// The current member's name, so the engine can tell "this one" from
        /// "one of the others".
        var selfName: String?
        /// The peers to DRAW over the current member, in load order, each
        /// with the transform its alignment recorded.
        var composed: [(name: String, state: SceneGPUState,
                        instances: InstanceTransforms?)] = []
        /// The CURRENT member's alignment transform, when it is the mobile
        /// one. See the note in `composePeers`.
        var selfInstances: InstanceTransforms?

        /// Builds a scene for every OTHER member, so the viewport can draw
        /// them over the current one.
        ///
        /// Each member is built on its own and the frames merge by DEPTH,
        /// which is exactly correct for opaque geometry: two independently
        /// rendered opaque layers merge to the image a single pass would
        /// have produced. That reuses the whole pipeline rather than
        /// teaching it about multiple structures.
        ///
        /// THE ALIGNMENT RIDES AS AN INSTANCE TRANSFORM. `Aligner` records a
        /// transform and never moves a coordinate, and the renderer already
        /// applies per-instance transforms for assemblies — so nothing here
        /// mutates a structure and `unalign` stays a deletion.
        func composePeers(_ state: SceneState, order: [String],
                          alignments: [String: StructureAlignment],
                          current: String?) {
            composed.removeAll()
            // **THE CURRENT MEMBER CAN BE THE ALIGNED ONE.**
            //
            // `gawp-cli` composes with the FIRST loaded member as the base
            // and the rest over it, so the mobile structure is always a
            // peer. This app's current member is the LATEST loaded, because
            // that is what the selection, the context bar and every other
            // surface mean by "the structure" — so `align 1d3z to 1ubq`
            // aligns the member the app is drawing as the base, and the
            // transform had nowhere to ride.
            //
            // Measured: with and without the `align` line, the app reported
            // "0 carrying an alignment transform" either way. The control
            // run is what made that visible; the aligned run alone looked
            // like a figure.
            selfInstances = nil
            if let current, let a = alignments[current.lowercased()] {
                selfInstances = try? InstanceTransforms(
                    device: renderer.device,
                    instances: [AssemblyInstance(
                        transform: a.transform, asymIDs: [],
                        provenance: "alignment onto \(a.referenceID)")])
            }
            guard let peers, order.count > 1 else { return }
            let currentKey = (current ?? "").lowercased()
            for name in order where name.lowercased() != currentKey {
                guard let placed = peers.structure(name) else { continue }
                guard let built = try? SceneRenderer.build(
                        scene: state, structure: placed.structure,
                        device: renderer.device, surfaces: .mesh,
                        selfName: name, peers: peers,
                        notify: { [weak self] line in
                            self?.notices.append("\(name): \(line)")
                        }) else { continue }
                var instances = built.instances
                if let a = alignments[name.lowercased()] {
                    instances = try? InstanceTransforms(
                        device: renderer.device,
                        instances: [AssemblyInstance(
                            transform: a.transform, asymIDs: [],
                            provenance: "alignment onto \(a.referenceID)")])
                }
                composed.append((name, built, instances))
                notices.append("compose   \(name) · "
                               + "\(placed.structure.atomCount) atoms"
                               + (alignments[name.lowercased()] != nil
                                  ? " (aligned)" : ""))
            }
        }

        func apply(_ state: SceneState, to s: Structure) {
            // Recorded here rather than in the view, which cannot take
            // another property. See `Engine.current`.
            Self.current = self
            lastScene = state
            lastStructure = s
            notices.removeAll()
            FrameCounter.sceneBuilds += 1
            guard let built = try? SceneRenderer.build(
                scene: state, structure: s, device: renderer.device,
                // **THE MESH, NOT THE RAYMARCH.** Marc, 2026-11-29:
                // *"`show surface` should hide the space-filling and show a
                // smooth molecular surface that matches the colour of the
                // current displayed structure."*
                //
                // The raymarched surface carries ONE palette slot for the
                // whole thing, so a rainbow protein came out in whichever
                // colour the first surfaced atom happened to have — and
                // `SceneRenderer` printed a caveat beside it rather than
                // drawing the right picture. The mesh is coloured per vertex
                // and is what the export and `gawp-cli` have always drawn,
                // so this also ends the viewport and the file disagreeing
                // about the same script.
                //
                // It costs a marching-cubes pass per scene change rather
                // than a shader uniform per drag. That is the price of the
                // picture being right, and it is paid once per statement
                // rather than once per frame.
                surfaces: .mesh,
                // **THE PEERS, so cross-structure phrases resolve.**
                //
                // Without them `residues of the mutant` put sticks on BOTH
                // structures: `structureScope` returns an empty selection
                // for another member's name, and with `peers` nil the engine
                // could not tell a peer from an unknown word and fell
                // through to the entity lookup. `show both` also refused,
                // correctly, because the app could only ever hold one.
                selfName: selfName,
                map: map,
                peers: peers,
                notify: { [weak self] line in self?.notices.append(line) })
            else { return }
            scene = built
            // **AND THE PALETTE'S SCALE BLOCK IS THIS FIGURE'S RAMP.**
            //
            // `ColourScheme` emits indices into 64 slots that hold whichever
            // ramp the figure uses; they point at the previous figure's ramp
            // until this runs. Set here, beside the scene the colours came
            // with, because every route that changes a figure comes through
            // this line — which is the property the one defect this codebase
            // keeps producing needs.
            renderer.useScale(built.scale)
            // **THE TRACER'S GEOMETRY IS THE SCENE'S.** Invalidated here, so
            // a figure that changed is not traced from the acceleration
            // structure of the one before it — which would be a correct,
            // converged, path-traced picture of the WRONG FIGURE, and the
            // most convincing wrong answer this renderer could produce.
            tracedRevision = -1
            // **AND SO IS THE PICK BUFFER, for the same reason.**
            //
            // `settle()` marks the ids stale when the CAMERA stops, and it
            // only fires on the transition into `.settled`. A figure that
            // loads while the view is already settled therefore never
            // reached it: the one raster frame had been spent before this
            // structure's geometry existed, leaving an empty id buffer that
            // nothing refreshed, and a click found no atom anywhere on a
            // figure plainly covered in them. The gate caught it as
            // "the figure reports no atom pixels at all".
            //
            // The figure changing is exactly as invalidating as the camera
            // moving, and this is where the figure changes.
            pickIDsStale = true
            // **THE SELECTION SURVIVES A REBUILD, which it did not.**
            //
            // `geometry` is REPLACED here: `SceneRenderer.build` returns a
            // new `GPUGeometry`, and the selection bitmask the app had
            // written went with the old object. Every `select` statement
            // rebuilds the scene, so the highlight was written and thrown
            // away in the same breath — measured 2026-11-26: the app wrote
            // 39 atoms into one buffer and the renderer drew from another
            // with 0 bits set, on every frame.
            //
            // It was invisible for two reasons. Hovering a margin line
            // writes the halo and returns WITHOUT rebuilding, so the one
            // path anybody had measured worked. And the old highlight was a
            // grown-sphere rim, so "no highlight" looked like a styling
            // choice rather than a dropped buffer.
            //
            // Carried across here rather than re-resolved by the app, so
            // that nothing which rebuilds a scene has to remember to. The
            // guard is the atom count: a different structure is a different
            // selection, and the app writes that one itself.
            let previousSelection = geometry.atomCount == built.geometry.atomCount
                ? geometry.selectedAtomIndices() : []
            geometry = built.geometry
            if !previousSelection.isEmpty {
                geometry.write(selectedIndices: previousSelection)
            }
            bonds = built.bonds
            ribbon = built.ribbon
            instances = built.instances
            // THE SCALE BELONGS TO THE FIGURE, NOT TO THE EXPORT.
            //
            // §4 rule ②: "a property-coloured figure without a scale is
            // uninterpretable." The exporter has drawn one since Phase 2 and
            // the VIEWPORT never did, so colouring by B-factor on screen gave
            // a rainbow with nothing to read it by — and then the exported
            // PNG carried a scale the user had never seen. RENDERER.md's
            // architecture is "the viewport IS the render"; a legend that
            // appears only on the way out is that claim being false in the
            // one place a reader would notice.
            legend = built.legend
            if let field = built.surfaceField {
                _ = try? surface?.upload(field)
            } else {
                // No surface in the script: drop the field rather than leave
                // the last one on screen under a scene that no longer asks
                // for it.
                surface = try? SurfaceRaymarch(device: renderer.device)
            }
            // **ONLY WHEN THE SCRIPT SAYS NOTHING ABOUT THE CAMERA.**
            //
            // This framed on EVERY rebuild, and every statement rebuilds —
            // so the camera was reset to fit the scene after each line, and
            // anything the author had done to it was undone. That is the
            // mechanism behind the gap `INTERFACE.md` recorded as "a zoom is
            // discarded by the next statement": the zoom was not forgotten,
            // it was overwritten here a frame later.
            //
            // Framing is a DEFAULT, not an override. A script that contains
            // a `look at`, a `turn`, a `pan` or a `zoom` has said where the
            // camera is, and `applyCamera` replays exactly those lines; one
            // that says none of them gets the scene fitted to the window,
            // which is what a fresh load should do.
            let saysWhereTheCameraIs = state.script.contains { line in
                guard let st = try? Canon.parse(line) else { return false }
                return ViewStatements.isCameraStatement(st)
            }
            // **AND ONLY WHEN WHAT IS LOADED HAS CHANGED.**
            //
            // The guard above stays true for a whole session until someone
            // touches the camera, so on its own it fitted the scene after
            // every statement: hide something and the view zooms onto what
            // is left, without being asked. See `framedFor` for the
            // measurement, and for the two symptoms I guessed wrongly
            // before taking one.
            // Reported whether or not it is used, so a check can ask
            // whether a statement WOULD have moved the view. `apply` is
            // not main-actor isolated and the report is, so it is hopped
            // rather than made nonisolated: the harness reads it on the
            // main actor between statements, never during one.
            let extent = (built.centre, built.radius)
            Task { @MainActor in InteractionTest.fittedExtent = extent }
            let loads = state.script.filter { line in
                (try? Canon.parse(line))?.verb == .load
            }
            if !saysWhereTheCameraIs, loads != framedFor {
                camera.frame(centre: built.centre, radius: built.radius)
                framedFor = loads
            }
        }
    }

    /// Turns a viewport click into the `select` statement it means.
    ///
    /// Nil clears the selection. The statement goes through the command layer
    /// like any other, so the halo is lit by `applySelection` reading the
    /// script back — never by this writing the bitmask directly. One route in,
    /// one route out, and the script always accounts for what is highlighted.
    /// One residue as the grammar spells it, or nil when it has no author
    /// number — the frame §9.1 makes load-bearing, and inventing a
    /// label-sequence number in its place would produce a statement that
    /// picks a DIFFERENT residue when anyone else runs it.
    /// The mean B-factor of a residue's atoms, or nil if it has none.
    ///
    /// For a predicted model this column holds pLDDT, which is the same
    /// number read the other way round — high is good rather than bad — so
    /// the TRACK decides how to colour it from the structure's method
    /// rather than guessing here.
    static func meanB(of residue: Int, in s: Structure) -> Float? {
        guard residue >= 0, residue < s.residues.count else { return nil }
        let range = s.residues[residue].atoms
        guard !range.isEmpty else { return nil }
        var total: Float = 0
        for i in range { total += s.atoms.bFactor[i] }
        return total / Float(range.count)
    }

    static func residuePhrase(_ r: Int, in s: Structure) -> String? {
        // **ONE SPELLING, IN `GAWPData`.** The ruler, the viewport, the
        // interaction rows and the annotation chips all have to produce the
        // SAME sentence for the same residue, or two of them open the same
        // atoms twice and neither closes the other.
        ResiduePhrase.of(r, in: s)
    }

    /// **WHAT TO SAY ABOUT THE RESIDUE UNDER THE POINTER.**
    ///
    /// Built from a `RibbonColumn` so the viewport and the sequence row
    /// produce the SAME sentence for the same residue — two of them would
    /// drift, and the two surfaces sit one above the other where a reader
    /// would see them disagree.
    ///
    /// A derived site is not known here, so a residue in one is named as a
    /// residue; the site's own marker is what names the site in the figure,
    /// and it carries its criterion in its tooltip.
    static func pointed(at r: Int, in s: Structure)
        -> (label: String, evidence: String?)? {
        guard r >= 0, r < s.residueCount else { return nil }
        let res = s.residues[r]
        let chain = s.chains[Int(res.chainIndex)].authAsymID
        let column = RibbonColumn(
            column: 0, residueIndex: r,
            oneLetter: Aligner.oneLetter(res.compID) ?? "X",
            secondary: nil, isObserved: res.isObserved,
            authorNumber: res.authSeqID.map { Int($0) })
        return column.pointed(inChain: chain)
    }

    /// **A CLICK OPENS A RESIDUE, AND A SECOND CLICK CLOSES IT.**
    ///
    /// Marc, 2026-11-27: *"When I click on a residue of a cartoon or
    /// surface, I want the full residue structure to appear, showing all
    /// atoms; it should disappear on a second click to deselect it, and
    /// Command-click should allow selection and display of multiple
    /// residues"*.
    ///
    /// Before this a click wrote `select <residue>` and nothing else. On a
    /// cartoon or a surface that lights the halo and draws no atoms, so the
    /// commonest thing anybody does with a structure — click a residue to
    /// see what it is — showed them the same ribbon with a glow on it.
    ///
    /// **WHAT IS OPEN IS READ OUT OF THE SCRIPT, NOT KEPT BESIDE IT.** §1
    /// makes the script the state, so the set of opened residues is exactly
    /// the set of `show <residue> as sticks` lines in it. A second copy
    /// would be a second truth: undo a line, edit the script, reload a
    /// session, and a remembered set would disagree with the figure while
    /// this one cannot.
    ///
    /// So a click is one of three things:
    ///
    ///   - a residue not yet open → `show … as sticks` plus a `select` of
    ///     everything now open
    ///   - a residue already open, clicked again → its `show` line is taken
    ///     back OUT of the script, and the selection shrinks to the rest
    ///   - the background → `select nothing`, and the open residues stay,
    ///     because clicking away from a molecule is not a request to undraw
    ///     what you asked for
    ///
    /// **⌘ IS WHAT MAKES IT ADDITIVE.** Without it a click on a new residue
    /// closes the others, which is what every viewer does and what somebody
    /// expects from a single click; with it, each click adds one.
    /// **WHAT A CLICK IN THE VIEWPORT DOES.**
    ///
    /// Extracted from the `MetalCanvas` initialiser on 2026-11-27: adding
    /// the ⌘ flag to `onClick` made that expression unsolvable in reasonable
    /// time, and this file's comments have twice recorded where its
    /// type-checker budget runs out.
    private func handleViewportClick(_ px: Int, _ py: Int, adding: Bool) {
        InteractionTest.clickWhyNot = "ran, reached no statement"
        // The closure this came out of ran where `engine` was already
        // unwrapped. No engine means no frame to pick from, which is the
        // answer it gave before.
        guard let engine else {
            InteractionTest.clickWhyNot = "no engine"; return
        }
                // PICK BY RENDERING ONE OFFSCREEN FRAME.
                //
                // The live path draws into a CAMetalDrawable, which carries
                // no readable id buffer, so the pick needs a frame it can
                // read back. Rendering one costs 2.36 ms at two million
                // atoms — imperceptible against a click — and it reuses the
                // picking `PickingTests` already holds exact at that size,
                // rather than adding a second path that could disagree.
                let (w, h) = engine.host.drawableSize
                // **READ THE FRAME ON SCREEN; DO NOT DRAW ANOTHER.**
                //
                // This rendered the whole scene again, offscreen, at full
                // resolution, to find one pixel — on every click. The second
                // render shared the renderer and its queue with the frame in
                // flight, and the canvas flashed magenta. `Picking.swift`
                // always said the ID buffer "the frame already wrote" was
                // the design; the live pass now writes one.
                guard w > 0, h > 0 else {
                    InteractionTest.clickWhyNot =
                        "drawable is \(w)x\(h)"; return
                }
                // AND THE CLICK BECOMES A `select` STATEMENT.
                //
                // §1 allows no route that does not write a script line, and
                // lighting the halo is a visible state change like any other.
                // Writing the selection bitmask straight from here — which is
                // what this did first — is the same violation as opening a
                // file without a `load`: the figure carries a highlight its
                // script cannot account for.
                //
                // Clicking the background clears it, which is what every
                // viewer does and what makes the halo dismissable without
                // hunting for a menu.
                // **THE ID BUFFER FIRST, THEN A RAY.**
                //
                // The buffer is the picture's own answer and cannot
                // disagree with what is on screen, so it is asked first.
                // It cannot answer for a SURFACE: `SurfaceRaymarch` writes
                // `bondSentinel` there — "drawn, but not a selectable atom"
                // — and its own comment has said since it was written that
                // resolving to the nearest atom "would be better still and
                // is not what this fixes".
                //
                // Marc asked for that on 2026-11-27: *"When I click on a
                // residue of a cartoon or surface …"*. A cartoon already
                // worked, because the ribbon writes each residue's first
                // atom. A surface click resolved to nothing at all, so
                // clicking the thing most figures are made of did nothing
                // and said nothing.
                //
                // `RayPick` is the fallback: the first atom the click's own
                // ray enters, which for a surface is the atom just beneath
                // the point clicked.
                let rayAtom: Int? = {
                    guard let s = structure else { return nil }
                    // **WHAT THE FIGURE IS SHOWING, in either form.** The
                    // impostors it draws, plus the atoms a surface was built
                    // over — a surface HIDES those, because it replaces
                    // them, so restricting to the visibility mask alone
                    // would make a click on a surface pick nothing at all.
                    //
                    // Restricted rather than open, so a click never selects
                    // something the figure is not showing: a hidden water in
                    // front of the protein would otherwise answer a click
                    // meant for the surface behind it.
                    var among = Selection(universe: s.atomCount)
                    for i in 0..<s.atomCount
                    where engine.geometry.isVisible(i) { among.insert(i) }
                    for i in engine.scene?.surfacedAtoms ?? [] {
                        among.insert(i)
                    }
                    guard among.count > 0 else { return nil }
                    let r = engine.camera.ray(throughPixel: px, py,
                                              width: w, height: h)
                    return RayPick.atom(s, origin: r.origin,
                                        direction: r.direction, among: among)
                }()
                let picked = engine.renderer.pickLive(x: px, y: py)
                guard let atom = picked ?? rayAtom,
                      let s = structure, atom < s.atomCount else {
                    InteractionTest.clickWhyNot =
                        "no atom at (\(px), \(py)): id buffer gave "
                        + "\(picked.map(String.init) ?? "nothing"), the ray "
                        + "gave \(rayAtom.map(String.init) ?? "nothing")"
                    // A click on the background clears a half-finished
                    // measurement too, or the next pick in any mode would be
                    // silently paired with a residue chosen minutes ago.
                    measureFrom = nil
                    onMeasurePending(nil)
                    clickSelect(nil)
                    return
                }
                // The whole RESIDUE, not the single atom. A structural
                // biologist thinks in residues, §5's own nouns are residues
                // and chains, and one atom of a sidechain is almost never
                // what the click meant.
                let r = Int(s.atoms.residueIndex[atom])
                guard r >= 0, r < s.residueCount else {
                    InteractionTest.clickWhyNot =
                        "atom \(atom) has residue index \(r), outside "
                        + "0..<\(s.residueCount)"
                    clickSelect(nil)
                    return
                }
                // **THE MEASURE TOOL, which until now did nothing at all.**
                //
                // Two picks make a statement. The first is remembered and
                // said out loud, because a tool that silently waits for a
                // second click is indistinguishable from one that ignored the
                // first — which is exactly how this read when the mode
                // existed and no gesture was behind it.
                if tool == .measure {
                    guard let from = measureFrom else {
                        measureFrom = r
                        onMeasurePending(ViewportLabels.label(of: r, in: s))
                        return
                    }
                    measureFrom = nil
                    onMeasurePending(nil)
                    guard let a = Self.residuePhrase(from, in: s),
                          let b = Self.residuePhrase(r, in: s) else { return }
                    onStatement("measure distance between \(a) and \(b)")
                    return
                }
        clickSelect(r, adding: adding)
    }

    private func clickSelect(_ residue: Int?, adding: Bool = false) {
        guard let s = structure else {
            InteractionTest.clickWhyNot = "no structure"; return
        }
        guard let r = residue else {
            // The background. The selection goes, the opened residues stay.
            onStatement("select nothing")
            return
        }
        // AUTHOR NUMBERING, because that is what the grammar's `residue N`
        // means and what §9.1 makes load-bearing. One copy of that rule, in
        // `residuePhrase`, shared with the measure tool.
        guard let phrase = Self.residuePhrase(r, in: s) else {
            InteractionTest.clickWhyNot =
                "residue index \(r) has no author numbering to name it with"
            return
        }
        // **THE RULE IS IN `ResidueOpening`, SHARED WITH THE RULER.** It
        // lived here and the ruler had no equivalent at all, so clicking a
        // residue in the sequence wrote a bare `select` and drew no atoms
        // while clicking the same residue on the molecule opened it. See
        // `ResidueOpening`.
        let open = ResidueOpening.after(click: phrase,
                                        open: openedResidues,
                                        adding: adding)
        onOpenResidues(open)
        // The selection follows what is open, so the halo and the sticks
        // cannot disagree about which residues are being looked at.
        onStatement(ResidueOpening.selectStatement(open))
        // **AND THE VIEW GOES THERE**, by the same rule and through the
        // same funnel as the ruler and the panel chips: Marc, 2026-12-02,
        // *"clicking on a residue should zoom and center on that residue"*.
        // See `ResidueOpening.lookStatement`.
        if let look = ResidueOpening.lookStatement(open) {
            onStatement(look)
        }
        InteractionTest.clickWhyNot = nil
    }

    /// The residues a click has opened, read out of the script: every
    /// `show <residue …> as sticks` line, in the order they were written.
    /// See `clickSelect`.
    private var openedResidues: [String] {
        sceneState.script.compactMap { line in
            guard let st = try? Canon.parse(line), st.verb == .show,
                  st.modifiers.contains(where: {
                      $0.kind == .asStyle && $0.canonical == "as sticks"
                  }),
                  let text = st.object?.text,
                  text.hasPrefix("residue ") else { return nil }
            return text
        }
    }

    /// **EVERY CAMERA STATEMENT, THROUGH THE WALK THE CLI USES.**
    ///
    /// This was `applyLookAt`, which handled `look at NOUN [from
    /// DIRECTION]` and nothing else, beside a second copy of the same logic
    /// in `gawp-cli`. Its own comment said why that was dangerous: "a script
    /// and the viewport disagreeing about where `look at the ligand` points
    /// would be a figure that cannot be reproduced from its own script."
    ///
    /// Four more camera statements arrived on 2026-11-25 - `turn the view`,
    /// `look along`, `save the view as` and `use the ... view` - so the two
    /// copies became `ViewStatements.apply`, called from here and from the
    /// CLI. Both also took the LAST `look at` and ignored every earlier
    /// line, which is wrong the moment a `turn` can follow one.
    ///
    /// Here rather than in the shell because this is where the camera is -
    /// reaching into the engine from the shell would be the second route
    /// into the viewport that `SceneRenderer` exists to prevent.
    /// **`refit` RE-FRAMES A SCRIPT THAT NEVER ASKED TO BE FRAMED.**
    ///
    /// The chrome's two insets are written by `GeometryReader`s a frame
    /// after the structure is drawn, and the bottom strip's height depends
    /// on what was loaded — 6VXX's eighteen chains make a taller sequence
    /// panel than 1UBQ's one. So the load frames to the chrome it can see,
    /// the chrome then grows, and the figure ends up under it: measured on
    /// 2026-12-10, 6VXX reached 8 pt past the bottom of the visible canvas
    /// while 1UBQ and 1ATP, whose panels do not grow as much, stayed inside.
    ///
    /// `applyCamera` already re-ran on an inset change, and for a script
    /// with `look at` in it that was enough: the walk re-frames against the
    /// new box. A script with no framing statement — which is every default
    /// load — had nothing to re-run, so the camera kept the distance the
    /// load gave it.
    ///
    /// Only from the inset change, because this builds an array of every
    /// atom and `applyCamera` is also on the drag path, where it is measured
    /// at 1.1 ms and has no business growing.
    private func applyCamera(refit: Bool = false) {
        guard let engine, let s = structure else { return }
        if refit {
            let attrs = s.renderAttributes()
            if attrs.atomCount > 0 {
                var spheres: [SIMD4<Float>] = []
                spheres.reserveCapacity(attrs.atomCount)
                for v in attrs.positionRadius {
                    spheres.append(SIMD4(v.x, v.y, v.z, v.radius))
                }
                // A `look at` later in the walk overwrites this, which is
                // why it needs no test for one.
                engine.fitVisible(spheres)
            }
        }
        // **FROM THE ORIENTED DEFAULT, NOT FROM WHERE THE CAMERA IS.**
        //
        // `turn` composes, so re-applying the script onto an already-turned
        // camera turns it again. The first version did exactly that and the
        // symptom was absurd: typing any statement after a drag spun the
        // molecule by the same amount again.
        if let home = engine.home { engine.camera.orientation = home }
        let selection = SelectionEngine(structure: s)
        // **THE TRAILING `turn` IS SPLIT OFF**, because it is the drag's own
        // sentence and the baseline a drag is measured from is the
        // orientation BEFORE it. Measuring from after it would make each
        // drag write an increment, and the script would grow one `turn` line
        // per gesture — the thing Marc's ruling chose against.
        //
        // **THE WHOLE TRAILING RUN SINCE 2026-11-26, not just a `turn`.**
        // A pan and a zoom write sentences of their own now, so the end of
        // a script can read `turn … / pan … / zoom …` in any order. Taking
        // only the last line would leave a `turn` inside `lines`, the
        // baseline would be recorded with that rotation already applied,
        // and the next drag would write an INCREMENT — the exact failure
        // the split exists to prevent, reintroduced by the two new verbs.
        var lines = sceneState.script
        var trailing: [String] = []
        while let last = lines.last, let st = try? Canon.parse(last),
              st.verb == .turn || st.verb == .pan || st.verb == .zoom {
            trailing.insert(last, at: 0)
            lines.removeLast()
        }
        let resolve: (ObjectPhrase) -> [SIMD4<Float>]? = { object in
            guard let sel = try? selection.resolve(object),
                  sel.count > 0 else { return nil }
            return Camera.spheres(of: Array(sel.atomIndices), in: s)
        }
        // **THROUGH THE VISIBLE BOX, THE SAME ONE THE LOAD FRAMES TO.**
        //
        // Without this the walk took `apply`'s defaults — the whole
        // drawable at 6% padding — while `fitVisible` had been framing the
        // load into the part of the viewport the panels do not cover since
        // 1.60. So `load 1hho` drew a molecule that fitted and `load 1hho`
        // plus `look at the protein` drew the same molecule clipped on all
        // four edges, with the scale bar stepping 10 Å to 5 Å to say so.
        let box = engine.visibleFrame
        ViewStatements.apply(lines, to: &engine.camera,
                             aspect: box.aspect, padding: box.padding,
                             fit: .sphereAboutPivot, spheres: resolve)
        // **THE BASELINE A DRAG IS MEASURED FROM.**
        //
        // A drag writes `turn the view <angle> degrees about <axis>`, and
        // the angle is the net rotation from whatever the SCRIPT puts the
        // camera at - not from wherever the last drag left it, or the
        // sentence would say the increment and the script would accumulate
        // one line per drag. See `writeDragSentence`.
        //
        // Recorded after the walk and before the trailing turn, which is
        // the only moment it is true.
        cameraBaseline = engine.camera.orientation
        if !trailing.isEmpty {
            ViewStatements.apply(trailing, to: &engine.camera,
                                 aspect: box.aspect, padding: box.padding,
                                 fit: .sphereAboutPivot, spheres: resolve)
            dragSentenceAngle = trailing
                .compactMap { try? Canon.parse($0) }
                .first(where: { $0.verb == .turn })?.modifiers
                .first(where: { $0.kind == .byAngle })?
                .operands.first.flatMap(Float.init)
            dragSentenceLine = trailing.first {
                (try? Canon.parse($0))?.verb == .turn
            }
        } else {
            dragSentenceAngle = nil
            dragSentenceLine = nil
        }
    }

    /// **A DRAG WRITES ONE SENTENCE, WHEN THE HAND STOPS.**
    ///
    /// One sentence per drag is Marc's ruling of 2026-11-25, chosen over a
    /// sentence per gesture increment and over leaving the camera
    /// unrecorded. That ruling also had it "replaced as the drag
    /// continues"; on 2026-12-02 he reversed that half, and it is written
    /// when the pointer rests or the button comes up. See
    /// `scheduleDragSentence` for the measurement. The sentence says the NET
    /// rotation from `cameraBaseline` — the orientation the rest of the
    /// script puts the camera at — so a minute of orbiting leaves one line
    /// and a readable diff instead of two hundred.
    ///
    /// Any two orientations differ by a single rotation about a single axis,
    /// which is what makes one sentence enough however long or crooked the
    /// drag was. `Camera.rotation(from:to:)` is that reduction, and it snaps
    /// a near-axis-aligned result so a quarter turn reads `about y` rather
    /// than `about the axis 0.001 1.000 -0.002`.
    ///
    /// Returning to the baseline REMOVES the sentence rather than writing
    /// `turn the view 0 degrees about y`: a script should not carry a line
    /// that does nothing, and a user who drags back to where they started
    /// has asked for the view they started with.
    private func writeDragSentence() {
        guard let engine, let base = cameraBaseline else { return }
        guard let r = Camera.rotation(from: base,
                                      to: engine.camera.orientation) else {
            if dragSentenceAngle != nil {
                onCameraReset()
                InteractionTest.dragSentences += 1
                dragSentenceAngle = nil
                dragSentenceLine = nil
            }
            return
        }
        let line = "turn the view \(Self.degrees(r.degrees)) degrees "
            + Camera.axisPhrase(r.axis)
        // THE WHOLE SENTENCE, not its angle. A tenth of a degree and three
        // decimals of axis are the resolution it is written at, so the same
        // text is the same rotation and there is nothing new to say.
        if line == dragSentenceLine { return }
        guard (try? Canon.parse(line)) != nil else { return }
        onCameraSentence(line)
        InteractionTest.dragSentences += 1
        dragSentenceAngle = r.degrees
        dragSentenceLine = line
    }

    /// **A HELD DRAG WRITES ITS SENTENCE WHEN THE POINTER RESTS.**
    ///
    /// Called for every change of the drag. It writes nothing; it puts off
    /// the one write that will happen `dragPause` after the last change, so
    /// a moving hand costs the script nothing and a hand that stops with
    /// the button down finds the margin right by the time the eye gets
    /// there. Release writes for itself and cancels this.
    ///
    /// The write lands while the tier is still `.interactive`, so the
    /// revision observer does not re-apply it to the camera: the hand is
    /// still the camera until it lets go.
    private func scheduleDragSentence() {
        dragPauseWork?.cancel()
        let work = DispatchWorkItem { writeDragSentence() }
        dragPauseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.dragPause,
                                      execute: work)
    }

    /// The angle, spelled the way the grammar spells it: whole degrees with
    /// no point, otherwise one decimal. `ParserClauses.consumeAngle` renders
    /// the same way, so a sentence written here parses back to itself.
    static func degrees(_ v: Float) -> String {
        v == v.rounded() ? String(Int(v)) : String(v)
    }

    /// A coordinate or a distance, spelled the way the grammar spells it:
    /// whole numbers with no point, otherwise ONE decimal.
    /// `ParserClauses.oneDecimal` renders the same way, so a sentence
    /// written here parses back to itself — and a tenth of an ångström is
    /// finer than any gesture a hand makes, so the same drag twice does not
    /// write two different lines.
    /// **ONE PATH TO THE CAMERA'S DISTANCE**, for the wheel and for the
    /// control on screen.
    ///
    /// The wheel's closure did this inline, so a second way to zoom meant a
    /// second copy of "move the camera, settle, write the sentence" — and
    /// the sentence is the part that must not be forgotten. §1 allows no
    /// state change without a statement and the camera is state, so a zoom
    /// that moved the figure and wrote no line would be the viewport
    /// click's old defect rebuilt in a new control.
    ///
    /// **AND THE SENTENCE IS WRITTEN WHEN THE SCROLL STOPS, not on every
    /// event of it.** Marc's ruling of 2026-12-02 was made about the drag:
    /// *"a number that changes sixty times a second cannot be read"*, and
    /// each write is a `SceneState.revision` that re-evaluates the whole
    /// shell. It is a rule about the SCRIPT, and the wheel was never given
    /// it — `theWheelZooms` posts four notches 80 ms apart and asks only
    /// whether the distance changed, which four events cannot fail to do.
    ///
    /// A trackpad sends a continuous stream of precise deltas, several per
    /// displayed frame. Measured on 1UBQ — the smallest structure there
    /// is — with `--zoomtest 5`, which exists because of this:
    ///
    ///     zoom  43 frames in 5.0 s (8.6 fps) over 84 scroll events
    ///     zoom  frame interval 116.7 ms median, 117.1 ms worst
    ///     zoom  43 sentence(s) written while the scroll was moving
    ///
    /// against 59.6 fps for a DRAG of the same figure in the same window.
    /// Nine frames a second with a 117 ms interval is Marc's *"structure
    /// moves and shakes when moving the screen"*, 2026-12-07: the figure
    /// lurches a seventh of a second at a time under the fingers.
    ///
    /// So: the hand on the control is an interaction, like a drag; the
    /// sentence is put off until `dragPause` after the last event; and the
    /// tier settles once it is written — written FIRST, because the
    /// revision observer re-applies the script's camera and a settle
    /// before the write would hand it the previous line.
    func zoomBy(_ factor: Float, _ engine: Engine) {
        engine.camera.zoom(factor: factor)
        engine.beginInteraction()
        scheduleZoomSentence(engine)
    }

    /// Puts off the one write that happens `dragPause` after the last zoom
    /// event. The twin of `scheduleDragSentence`, and deliberately the same
    /// pause: a hand that stops scrolling and a hand that stops dragging
    /// are the same hand, and a script that caught up at two different
    /// speeds would read as haunted.
    private func scheduleZoomSentence(_ engine: Engine) {
        zoomPauseWork?.cancel()
        let work = DispatchWorkItem { writeZoomSentence(engine) }
        zoomPauseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.dragPause,
                                      execute: work)
    }

    /// **NOT MEMOISED on the line, unlike the drag's.**
    ///
    /// `writeDragSentence` skips a write whose text equals the last one it
    /// wrote, which is safe there because a turn that lands back where it
    /// started has nothing to say. It is NOT safe here: `pan` and `turn`
    /// also write to the trailing camera, so zooming out, rotating, and
    /// zooming back to the same distance would find the remembered line
    /// equal and leave the script with the rotation and no zoom.
    private func writeZoomSentence(_ engine: Engine) {
        zoomPauseWork = nil
        let line = "zoom the view to "
            + "\(Self.coordinate(engine.camera.distance)) angstroms"
        if (try? Canon.parse(line)) != nil { onCameraSentence(line) }
        engine.settle()
    }

    /// **A ZOOM CONTROL THAT IS NOT A MOUSE.**
    ///
    /// Marc, 2026-11-29, choosing it from three readings of *"the zoom
    /// scroller wheel we built is not present"*: an on-screen control in the
    /// viewport, so zoom does not depend on owning a scrolling mouse. The
    /// wheel itself has worked since 2026-11-26 and the gate drives a real
    /// `CGEvent` at it; what was missing was anything to look at.
    ///
    /// Three ways to use one control, all through `zoomBy`: the two buttons
    /// step by a quarter, and dragging anywhere on the capsule zooms
    /// continuously, which is the scrubbing a scroller is for.
    ///
    /// **IT IS CHROME AND IT STAYS OUT OF FIGURES.** `isRenderingSnapshot`
    /// keeps it out of every stored figure and screenshot, like the entry
    /// fields and the filter chips, and it is drawn only when there is a
    /// scene to move — a control over an empty viewport is a button that
    /// does nothing.
    ///
    /// **ON FABLE'S OVERLAY BUDGET**, whose rule is "at most three
    /// persistent things sit on the viewport, none in the top half": this is
    /// a fourth, on the trailing edge, below the midline. Marc asked for it
    /// by name, which is the only thing that spends a design rule here.
    /// Recorded rather than spent quietly.
    @ViewBuilder func zoomControl(_ engine: Engine) -> some View {
        if !GAWPApp.isRenderingSnapshot, engine.scene != nil {
            VStack(spacing: 0) {
                Button { zoomBy(1 / 1.25, engine) } label: {
                    Text(verbatim: "+")
                        .font(.system(size: CGFloat(TypeScale.size(.title)),
                                      weight: .medium))
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Zoom in. Dragging this control zooms continuously.")
                Rectangle()
                    .fill(swiftUIColour(theme.border).opacity(0.6))
                    .frame(width: 18, height: 1)
                Button { zoomBy(1.25, engine) } label: {
                    Text(verbatim: "\u{2212}")
                        .font(.system(size: CGFloat(TypeScale.size(.title)),
                                      weight: .medium))
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Zoom out. Dragging this control zooms continuously.")
            }
            .foregroundStyle(swiftUIColour(theme.text))
            .glassSurface(theme, radius: Chrome.wellRadius)
            // **DRAG TO SCRUB.** Up is in, the direction the wheel moves for
            // the same result. Per delta rather than accumulated, so a long
            // drag is a smooth zoom rather than a jump when it ends, and
            // clamped so a fast flick cannot invert the factor.
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { v in
                        let step = Float(-v.translation.height) / 400
                        zoomBy(1 / (1 + max(-0.5, min(0.5, step))), engine)
                    })
            .padding(.trailing, Chrome.tight)
            .accessibilityLabel("Zoom")
        }
    }

    /// **THE `help` LINK ON THE CANVAS, WHERE `close` IS ON THE PAGE.**
    ///
    /// Marc, 2026-12-07: *"move the 'help' link so it is in the same
    /// position as the 'close' link is on the help panel"*. It was at the
    /// top LEFT; `close` is top RIGHT, on the baseline of the page's
    /// display-size title. Open the page and close it again and the
    /// pointer does not travel at all now.
    ///
    /// **IT IS DRAWN IN THE SAME OVERLAY AS `HelpPage`, and that is the
    /// whole of why it lands in the same place.** It first went into the
    /// splash's overlay near the top of the chain, and that container is
    /// not the one the page is laid out in:
    ///
    ///   * it is full bleed to the WINDOW, so `help` was drawn behind the
    ///     script column — invisible and unclickable. Photographed on 1UBQ
    ///     at 1440x900: nothing blue anywhere along the top of the canvas.
    ///   * padding it clear of the margin by `requests.marginWidth` fixed
    ///     the across, and left it 30 pt ABOVE `close`, because that
    ///     container also starts under the title bar and the page's does
    ///     not.
    ///
    /// Two constants would have closed that gap and both would have been
    /// wrong at the next window chrome or type scale. Sharing the
    /// container is one fact instead of two numbers — and the `else`
    /// is also what keeps `help` off the screen while the page is open,
    /// which no longer needs a rule of its own.
    ///
    /// The invisible `GAWP` sets the baseline for the same reason: `close`
    /// sits in an `HStack(alignment: .firstTextBaseline)` beside a
    /// display-size title, so its height off the top is the difference
    /// between two font metrics. See `HelpPage.topStrip`, which this
    /// mirrors rather than copies.
    @ViewBuilder private var canvasHelpLink: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline,
                   spacing: CGFloat(IconMetrics.gridUnit) * 3) {
                Text("GAWP")
                    .font(.system(size: CGFloat(TypeScale.size(.display)),
                                  weight: .semibold))
                    .hidden()
                    .accessibilityHidden(true)
                Spacer(minLength: CGFloat(IconMetrics.gridUnit) * 2)
                // **`reset` SITS IN THE SAME ROW AS `help`, not beside
                // it in a container of its own.** The row is an
                // `HStack(alignment: .firstTextBaseline)`, so sharing it
                // is what makes the two words sit on one baseline at any
                // type scale — the same argument the comment above makes
                // for `help` sharing the help page's container. Two
                // paddings would have agreed today and parted at the next
                // type scale.
                Button(action: onResetSession) {
                    Text("reset")
                        .font(.system(size: CGFloat(TypeScale.size(.body)),
                                      design: .monospaced))
                }
                // **THE LINK REPORTS WHERE IT IS.** `--resettest` posts a
                // real click, and the alternative was computing the
                // position from these paddings — which would test my
                // arithmetic and blame the link when it missed. See
                // `InteractionTest.resetLinkFrame`.
                .background(
                    GeometryReader { geo in
                        Color.clear.onAppear {
                            InteractionTest.resetLinkFrame =
                                geo.frame(in: .global)
                        }
                        .onChange(of: geo.frame(in: .global)) { _, new in
                            InteractionTest.resetLinkFrame = new
                        }
                    })
                .buttonStyle(.plain)
                .foregroundStyle(swiftUIColour(theme.accent))
                .help("Clear the session and go back to the splash")
                Button { requests.showingHelp = true } label: {
                    Text("help")
                        .font(.system(size: CGFloat(TypeScale.size(.body)),
                                      design: .monospaced))
                }
                .buttonStyle(.plain)
                .foregroundStyle(swiftUIColour(theme.accent))
                .help("Every sentence the viewer understands")
            }
            .padding(.horizontal, CGFloat(IconMetrics.gridUnit) * 4)
            .padding(.top, CGFloat(IconMetrics.gridUnit) * 3)
            Spacer()
        }
    }

    static func coordinate(_ v: Float) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(r)
    }


    /// **Turns the lasso's path into the `select` statement it means.**
    ///
    /// Every residue is projected through the same `ViewportLabels.place`
    /// the labels use, so the lasso and the labels can never disagree about
    /// where a residue is on screen. Residues whose anchor falls inside the
    /// path are collected and written as one statement — §1 allows no state
    /// change without a script line, which is what makes a drag legal here:
    /// it is a way of typing.
    ///
    /// An empty lasso selects nothing and says nothing, rather than clearing
    /// the selection: a stray click-drag of two pixels should not silently
    /// discard what the user had.
    /// **THE CAMERA AN EXPORT USES, which is not quite the one on screen.**
    ///
    /// `Camera.viewportShift` moves the picture's centre line so the figure
    /// sits in the middle of what the chrome leaves visible. A PNG, a PDF
    /// and a traced figure have no chrome over them, so they take the same
    /// camera with the shift removed — otherwise every exported figure
    /// would be off-centre by half the margin, which is the defect this
    /// whole change is about, moved into the files.
    /// **AND IT DOES NOT PAY FOR A TURN IT CANNOT MAKE.**
    ///
    /// Since 2026-12-10 the camera fits a sphere about the pivot so that no
    /// rotation can clip the figure (Marc's ruling, and `Camera.Fit`). A
    /// still has no rotation: the allowance is pure white space in the file.
    /// Measured on 1UBQ as cartoon through `--export nature-single-column`,
    /// the figure fell from filling 16% of the page to 7%, under the gate's
    /// own 10% floor, and the fix for that is not to lower the floor.
    ///
    /// **A RATIO, NOT A REFIT.** Re-framing here would throw away a `zoom`
    /// or a `look at` the person typed and export a composition they did not
    /// ask for. So both fits are computed from the same points and the same
    /// aspect, and the distance is scaled by what the tighter one would have
    /// given: a view at the load's framing comes out tight, a view zoomed
    /// into a detail stays zoomed in by the same factor.
    private var exportCamera: Camera {
        guard let engine else { return Camera() }
        return Self.still(engine.camera, in: engine)
    }

    /// `Camera.asStill` with this app's points and this view's box, so the
    /// PNG path and the vector path cannot drift apart.
    /// The structure comes from the ENGINE (`lastStructure`), not from the
    /// view: the vector path is a static function and has no view, and two
    /// sources for "which molecule is on screen" is how a PDF comes to be
    /// framed for a different structure from the PNG beside it.
    static func still(_ camera: Camera,
                      in engine: CanvasWorkspace.Engine) -> Camera {
        let box = engine.visibleFrame
        guard let s = engine.lastStructure else {
            return camera.asStill(points: [], aspect: box.aspect,
                                  padding: box.padding)
        }
        let attrs = s.renderAttributes()
        var points: [SIMD4<Float>] = []
        points.reserveCapacity(attrs.atomCount)
        for v in attrs.positionRadius {
            points.append(SIMD4(v.x, v.y, v.z, v.radius))
        }
        return camera.asStill(points: points, aspect: box.aspect,
                              padding: box.padding)
    }

    private func finishLasso() {
        defer { lasso = [] }
        guard let engine, let s = structure, lasso.count >= 3 else { return }
        let (vw, vh) = engine.host.drawableSize
        guard vw > 0, vh > 0 else { return }
        // The gesture is in view points and the projection is 0...1, so the
        // path is normalised by the view's own size rather than the
        // drawable's, which differ by the backing scale.
        let size = viewSize
        guard size.width > 1, size.height > 1 else { return }
        // **THE ID BUFFER, WHICH IS WHAT A CLICK ALREADY USES.**
        //
        // This projected EVERY residue in the structure and tested the
        // projections against the path, so the lasso selected what the user
        // could not see: residues hidden by `hide everything`, residues
        // behind the molecule, and the waters. A loop round four residues of
        // 1UBQ came back naming residues 100 to 134 of a 76-residue protein.
        // A click has always gone through `pickLive` and answered correctly,
        // so the two disagreed about what was under the same pixels.
        //
        // `pickLive(inLasso:)` is that query over a polygon. It has existed
        // in `Picking.swift` since task 2.7 as `Frame.atoms(inLasso:)` and
        // nothing had ever called it — `RENDERER.md` pairs the point and the
        // polygon in one task precisely because they are the same query.
        //
        // The path goes to DRAWABLE PIXELS, which is the space the buffer is
        // in and the space `pickLive(x:y:)` takes: view points times the
        // backing scale.
        let scale = CGFloat(vw) / size.width
        let polygon = lasso.map {
            SIMD2(Float($0.x * scale), Float($0.y * scale))
        }
        var numbers: [Int] = []
        var chain: String?
        var seen = Set<Int>()
        for atom in engine.renderer.pickLive(inLasso: polygon).sorted() {
            guard atom >= 0, atom < s.atomCount else { continue }
            let r = Int(s.atoms.residueIndex[atom])
            guard r >= 0, r < s.residueCount, seen.insert(r).inserted else {
                continue
            }
            let res = s.residues[r]
            guard let n = res.authSeqID else { continue }
            let c = s.chains[Int(res.chainIndex)].authAsymID
            // ONE CHAIN. The grammar's phrase names a chain, and a lasso
            // across two of them would need two statements; taking the first
            // and saying so beats writing a line that means something else.
            if chain == nil { chain = c }
            guard c == chain else { continue }
            numbers.append(n)
        }
        guard let chain, let phrase = SelectionPhrase.residues(numbers,
                                                              chain: chain)
        else { return }
        onStatement("select \(phrase)")
    }


    /// **THE EXPORT, LIFTED OUT OF ITS CLOSURE.**
    ///
    /// It was a 228-line closure inside `.onChange`, and a closure is
    /// ONE EXPRESSION as far as the type-checker is concerned. That made
    /// this view unextendable: adding a single stored property to it
    /// pushed the solver past its budget and failed the build with
    /// "unable to type-check this expression in reasonable time" —
    /// reported, each time, on an unrelated trivial line fifty or more
    /// further down, so three different innocent `+` chains were broken
    /// up before the real shape of the problem was visible.
    ///
    /// A method is type-checked on its own. Nothing here changed but
    /// where it lives and the `guard` below, which the enclosing scope
    /// used to provide.

    /// Lifted out of the body's modifier chain, which had reached the
    /// type-checker's limit: adding one `.onChange` failed the build on
    /// this overlay, which had not changed. A computed property is
    /// type-checked separately.

    /// The shift-drag pan, lifted out of the body for the same reason
    /// as `ramachandranOverlay`: this view's modifier chain is at the
    /// type-checker's limit, and each addition fails the build on
    /// whichever untouched neighbour it happens to land on.
    /// **RIGHT-CLICK ON THE FIGURE.**
    ///
    /// Fable: the context menu shows the same registry items, filtered, so
    /// the verb sits about 20 pt from its object instead of at the far
    /// right of the window. Every item writes a sentence through
    /// `onStatement`, like the menu bar and the command bar — §1 allows no
    /// other route.
    ///
    /// It names what it will act on when something is selected, because an
    /// item that does not say what it acts on is the "Show as" dropdown's
    /// problem in a new place.
    @ViewBuilder private var viewportContextMenu: some View {
        // **THE POLYMER THAT IS ACTUALLY THERE**, not "the protein".
        //
        // Hardcoding it would write `show the protein as cartoon` on a DNA
        // duplex, which selects nothing and reports nothing — the defect
        // `LoadDefaults.polymerSubject` exists to prevent, and which the
        // context bar has avoided since it was written. Caught by the test
        // that asserts a duplex is offered "the nucleic acid".
        let fallback = structure.map(LoadDefaults.polymerSubject)
            ?? "the protein"
        let subject = sceneState.selected ?? fallback
        Text(sceneState.selected.map { "Selected: \($0)" }
             ?? "No selection — acting on \(fallback)")
        Divider()
        Menu("Show \(subject) As") {
            // From the catalogue, not typed again here: this list and
            // the selection popover's were about to be two copies.
            ForEach(MenuCatalogue.styles, id: \.self) { style in
                Button(style.capitalized) {
                    onStatement("show \(subject) as \(style)")
                }
            }
        }
        Menu("Colour \(subject)") {
            // **`MenuCatalogue.ramps`, like the styles one line above.**
            //
            // This was the same five ramps typed again in a different
            // order: the menu bar offered chain, B-factor, rainbow,
            // element, secondary structure and the right-click offered
            // chain, element, secondary structure, B-factor, rainbow. The
            // ORDER being different is how it was spotted; the cost is
            // that a ramp added to the catalogue appeared in one menu and
            // not the other, silently, which is this repository's
            // commonest defect and the reason `styles` is shared here.
            ForEach(MenuCatalogue.ramps, id: \.self) { ramp in
                Button(ramp.capitalized) {
                    onStatement("colour \(subject) \(ramp)")
                }
            }
        }
        Button("Hide \(subject)") { onStatement("hide \(subject)") }
        Button("Look at \(subject)") { onStatement("look at \(subject)") }
        Divider()
        Button("Select Nothing") { onStatement("select nothing") }
    }

    private var panGesture: some Gesture {
            DragGesture().modifiers(.shift)
                .onChanged { v in
                    if TitleStrip.owns(v.startLocation) { return }
                    engine?.beginInteraction()
                    let dx = Float(v.translation.width - lastDrag.width)
                    let dy = Float(v.translation.height - lastDrag.height)
                    // **IN FRACTIONS OF THE VIEW'S HALF-HEIGHT, NOT IN
                    // POINTS.**
                    //
                    // `Camera.pan` multiplies what it is given by
                    // `distance * tan(fov/2)`, which is the world-space
                    // half-height of the view: its arguments are therefore
                    // fractions of that, and one unit means "half a screen".
                    // This passed raw point deltas, so a 60 pt shift-drag
                    // at distance 7.5 moved the target about 120 Å and the
                    // molecule left the window — measured 2026-11-26, and
                    // the viewport came back empty.
                    //
                    // The HEIGHT for both axes, because that is the
                    // dimension the half-height is of; using the width for
                    // dx would make a pan diagonal on any window that is
                    // not square.
                    let half = Float(max(viewSize.height, 1)) / 2
                    engine?.camera.pan(dx: dx / half, dy: dy / half)
                    lastDrag = v.translation
                }
                .onEnded { _ in
                    lastDrag = .zero
                    engine?.settle()
                    // **AND THE SCRIPT LEARNS WHERE THE FIGURE IS
                    // CENTRED.** Until 2026-11-26 a pan changed the camera
                    // and wrote nothing, so `applyCamera` — which rebuilds
                    // the camera FROM the script after every statement —
                    // undid it on the next line. Absolute, so replaying is
                    // exact and a second pan revises this line rather than
                    // adding one.
                    if let t = engine?.camera.target {
                        onCameraSentence(
                            "pan the view to \(Self.coordinate(t.x)) "
                            + "\(Self.coordinate(t.y)) \(Self.coordinate(t.z))")
                    }
                }
    }


    /// **`export the ligand as pdb` — COORDINATES OUT.**
    ///
    /// Marc picked it off fable's E.7 list on 2026-11-27: *"write what you
    /// have selected out to a file you can open in PyMOL or send to
    /// someone"*. GAWP could write pictures and scripts and not one
    /// coordinate.
    ///
    /// **WHAT GETS WRITTEN IS WHAT THE SENTENCE NAMES, and when it names
    /// nothing, what is SELECTED.** `export as pdb` after `select the water
    /// within 5 Å of the ligand` writes those waters, which is the shape the
    /// request always takes: you find the thing, then you send it. With
    /// neither an object nor a selection it writes everything — never
    /// nothing, and never silently.
    ///
    /// The refusals are loud because a coordinate file is read by a program:
    /// a PDB with a renamed chain or a wrapped serial parses perfectly and
    /// says something else. See `CoordinateWriter.pdbRefusal`.
    private func exportCoordinates(_ format: String) {
        guard let structure else {
            onExportRefused("`export as \(format)` NOT WRITTEN — nothing is "
                + "loaded, so there are no coordinates to write.")
            return
        }
        guard let writing = CoordinateWriter.Format(
                rawValue: format == "mmcif" ? "cif" : format) else {
            onExportRefused("`export as \(format)` NOT WRITTEN — GAWP writes "
                + "coordinates as `pdb` or `cif`.")
            return
        }
        // The sentence's own object, then the selection, then everything.
        let phrase = ExportClause.objectOf(sceneState.script)
            ?? sceneState.selected
        let selection: Selection
        if let phrase {
            guard let object = try? Canon.parse("select \(phrase)").object,
                  let sel = try? SelectionEngine(structure: structure)
                      .resolve(object) else {
                onExportRefused("`export \(phrase) as \(format)` NOT "
                    + "WRITTEN — `\(phrase)` does not resolve to any atoms "
                    + "in \(structureName ?? "this structure").")
                return
            }
            selection = sel
        } else {
            selection = Selection.all(universe: structure.atomCount)
        }
        guard selection.count > 0 else {
            onExportRefused("`export as \(format)` NOT WRITTEN — "
                + "\(phrase.map { "`\($0)`" } ?? "the selection") is empty, "
                + "and an empty coordinate file is not a file anybody wants.")
            return
        }
        let text: String
        do {
            text = try CoordinateWriter.text(
                structure, selection: selection, as: writing,
                title: structureName ?? structure.id)
        } catch let r as CoordinateWriter.Refusal {
            onExportRefused("`export as \(format)` NOT WRITTEN — \(r.reason)")
            return
        } catch {
            onExportRefused("`export as \(format)` NOT WRITTEN — \(error)")
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes =
            [UTType(filenameExtension: writing.rawValue) ?? .plainText]
        panel.nameFieldStringValue =
            (structureName?.lowercased() ?? structure.id.lowercased())
            + "." + writing.rawValue
        panel.message = "\(selection.count) atom(s) of "
            + "\(structure.atomCount) — serials renumbered, author residue "
            + "numbering kept."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            onExportRefused("\(url.lastPathComponent) could not be written: "
                + "\(error.localizedDescription)")
            return
        }
        // `onExportRefused` is the export's own channel and carries its
        // successes too — `writeVector` says "Wrote N cartoon facets"
        // through it. The name is older than the uses.
        onExportRefused("Wrote \(selection.count) atom(s) to "
            + "\(url.lastPathComponent). Serials are renumbered from 1; the "
            + "author's residue numbering is unchanged.")
    }

    /// **THE GROUND THE SCRIPT STATES, adopted wherever a script arrives.**
    ///
    /// §1: the script is the figure, so a background the script states is the
    /// figure's background — in the viewport and in the file. `performExport`
    /// reads `engine.statedGround` and falls back to a `FigureAppearance`
    /// built once at launch, which is why this must be set on EVERY path a
    /// script can enter by.
    ///
    /// It was set on two of the three. `run()` and `rebuildFromScript()`
    /// adopted it; `open(_:)` did not, so a script opened from a file or by
    /// double-clicking it — the way anyone actually opens one — exported
    /// `colour the background in black` as a WHITE file while the viewport
    /// showed black. Built, and wired to some of the callers: this project's
    /// own commonest defect, and the reason this is a named function rather
    /// than a third copy of four lines.
    ///
    /// The gate could not catch it either: the check that measures the app's
    /// own ⌘E needs a drawn window, and it had declined to measure on every
    /// run since it was written because the screen was locked.
    @MainActor
    static func adoptStatedGround(_ ground: String?) {
        // NOT through `Engine.current`, which is nil until a structure has
        // been applied: see `Engine.stated`.
        CanvasWorkspace.Engine.stated = ground.map {
            var a = FigureAppearance()
            a.background = $0
            return a.groundColour
        }
    }

    /// **TURN THE STRUCTURE THE RIGHT WAY UP**, once KLIFS or GPCRdb has
    /// said which end is which.
    ///
    /// Marc, 2026-12-03: kinases N-lobe up, GPCRs with the TM helices
    /// vertical. The shell does the fetching and the canvas owns the
    /// camera, so it arrives as a request. A method rather than a closure
    /// because this file's type checker gives up on another line in the
    /// modifier chain.
    private func performReorient(_ wanted: Bool) {
        guard wanted else { return }
        requests.reorientRequested = false
        guard let s = structure else { return }
        // The engine redraws continuously, so moving the camera is
        // enough — exactly as it is for a drag.
        engine?.reorient(s)
    }

    private func performExport(_ wanted: Bool) {
        // The closure ran where `engine` was already unwrapped. No
        // engine means no frame to export, which is the answer it gave
        // before.
        guard wanted, let engine else { return }
            requests.exportRequested = false
            let asked = ExportClause.read(sceneState.script)
            // A FORMAT THE APP CANNOT WRITE IS REFUSED BY NAME,
            // ON THE APP'S OWN SURFACE.
            //
            // `VectorExport.writePDF` exists and is wired into
            // `gawp-cli` only; SVG has no container anywhere. Writing a
            // PNG under either name is the silent wrong answer R2
            // forbids, and it is the exact claim the store description
            // had to be corrected for.
            //
            // My first version raised an `NSAlert`, which INTERFACE.md
            // §7.3 bans outright and `AppSurfaceTests.noModals` catches
            // by name. The ban is right: a refusal belongs in the card
            // stack with every other thing the app has to say, where it
            // can be read twice and copied, not in a dialog that has to
            // be dismissed before the script can be edited.
            // SVG IS STILL REFUSED, BY NAME, ON THE APP'S OWN SURFACE.
            //
            // There is no SVG container anywhere in GAWP — the vector
            // writer emits PDF — so a raster under an `.svg` name would
            // send a journal that asked for vector a bitmap instead.
            // That is the silent wrong answer R2 forbids, and it is the
            // claim the store description had to be corrected for.
            //
            // An earlier version raised an `NSAlert`, which
            // INTERFACE.md §7.3 bans outright and
            // `AppSurfaceTests.noModals` catches by name. The ban is
            // right: a refusal belongs in the card stack where it can be
            // read twice and copied, not in a dialog that must be
            // dismissed before the script that caused it can be edited.
            // **COORDINATES ARE NOT A FIGURE, and the figure path must
            // not run for them.** `export the ligand as pdb` writes atoms,
            // so there is nothing to render, no preset to honour and no DPI
            // to warn about. Before the figure path, because every line
            // below it is about pixels.
            if FigureFormat.isCoordinates(asked.format) {
                exportCoordinates(asked.format)
                return
            }
            let container = RasterExport.Container(rawValue: asked.format)
            // **BOTH VECTOR CONTAINERS, ASKED OF THE TYPE.** This was
            // `asked.format == "pdf"`, and task 4b.6's SVG writer would
            // have been reachable from `gawp-cli` and not from ⌘E — the
            // same split that made 4b.5 necessary, one format later.
            let vector = FigureContainer(rawValue: asked.format)
                .flatMap { FigureFormat.isVector($0.rawValue) ? $0 : nil }
            guard container != nil || vector != nil else {
                onExportRefused(
                    "`export as \(asked.format)` has no container in "
                    + "GAWP. A raster under that name would send a "
                    + "journal asking for vector a bitmap instead. "
                    + "Use `export as pdf` or `as svg`, which are vector "
                    + "for the cartoon and label layers.")
                return
            }
            // THE PRESET WINS, AND THE APP SAYS SO. `export at
            // 1200x900` is §12.1's own worked example; the preset is the
            // right winner because it is what a journal requires, and §1
            // makes the script the state — so a script saying one size
            // and a file being another has to be stated. The CLI states
            // it; the app wrote the preset's size in silence.
            if asked.sizeDiffersFromPreset, let size = asked.askedSize {
                onExportRefused(
                    "The script asks for \(size); \(asked.preset.rawValue) "
                    + "wins, because it is what the journal requires.")
            }
            let width = asked.preset.pixelWidth()
            let (vw, vh) = engine.host.drawableSize
            guard vw > 0, vh > 0 else { return }
            let height = Int((Double(width) * Double(vh)
                              / Double(vw)).rounded())
            // **THE STATED GROUND WINS, HERE AS IN THE VIEWPORT.**
            //
            // This read `figureGround(figureAppearance)` alone, and
            // `figureAppearance` is a `let` built once and never updated —
            // so `colour the background in black` gave a black viewport and
            // a WHITE PNG. The viewport has honoured `engine.statedGround`
            // since 2026-11-28 and `gawp-cli` reads `scene.ground`; the app's
            // own ⌘E was the third reader and the only one still guessing.
            // §1 says the script is the figure, and a background the script
            // states is part of the figure. Found in fable's end-to-end
            // review, 2026-11-29.
            //
            // The DEFAULT is unchanged and still `figureGround`: a figure
            // that says nothing about its ground leaves the app on white,
            // whatever appearance the window happens to be wearing.
            let g = engine.statedGround ?? Self.figureGround(figureAppearance)
            // The raster frame is for the RASTER containers only. A PDF
            // re-renders its own raster layer without the ribbon, inside
            // `VectorFigure`, because a hybrid figure that carried a
            // raster of its own vector cartoon would be the claim R2
            // forbids wearing a better disguise.
            var frame: ImpostorRenderer.Frame?
            var transparentLayers: [TransparentFigure.Layer] = []
            if container != nil {
                // THE MATERIAL REACHES THE EXPORT TOO. It took the
                // `.matte` default here as well, so a figure composed
                // with `use the Glass style` exported matte from the app
                // and glossy from the CLI — the same scene, two pictures.
                // **BUILT FOR EXPORT, NOT TAKEN FROM THE VIEWPORT.**
                //
                // This rendered `engine.geometry/bonds/ribbon/instances` —
                // the LIVE scene, which `Engine.apply` builds with the
                // default `.raymarch` surfaces. A raymarched surface hides
                // the atoms under it and lives as an SDF field that
                // `ImpostorRenderer.render` has no path for, so a PNG of
                // `show the protein as surface` contained neither the
                // surface nor the atoms it covers: an empty figure, written
                // without a word. The live scene also carries no peers, so
                // a superposition exported as one structure, unaligned.
                //
                // Rebuilt here with `.mesh` and the peers, exactly as
                // `writeScriptFigure` and `gawp-cli` do — three callers of
                // one builder rather than one of them improvising. Found in
                // fable's end-to-end review, 2026-11-29.
                let forExport = structure.flatMap {
                    try? SceneRenderer.build(
                        scene: sceneState, structure: $0,
                        device: engine.renderer.device,
                        surfaces: .mesh, selfName: structureName,
                        peers: peers, notify: { _ in })
                }
                frame = try? engine.renderer.render(
                    geometry: forExport?.geometry ?? engine.geometry,
                    bonds: forExport?.bonds ?? engine.bonds,
                    ribbon: forExport?.ribbon ?? engine.ribbon,
                    instances: forExport?.instances ?? engine.instances,
                    camera: exportCamera, width: width, height: height,
                    clear: MTLClearColorMake(Double(g.r), Double(g.g),
                                             Double(g.b), 1),
                    // **SETTLED, like the CLI's.** This was 1, so the
                    // same script written by the same person produced an
                    // anti-aliased figure from `gawp-cli` and an aliased
                    // one from the app — in a tool whose output is meant
                    // for journals. The comment a few lines above
                    // records the previous instance of this exact
                    // divergence, in this exact function.
                    samples: ExportSampling.settle,
                    material: Self.figureMaterial(sceneState),
                    // Only `forExport` can carry one: the engine's own
                    // fields are buffers, not a built scene, so there is
                    // nothing to fall back to and nothing lost by saying
                    // so plainly.
                    transparent: forExport?.transparentSurface.map {
                        ($0, forExport?.surfaceAlpha ?? 1)
                    })
                // A render that produced nothing says so. It returned
                // in silence, and the caller's "The figure was written"
                // ran only on the branch below — so an export that failed
                // here simply stopped, with the save panel already
                // dismissed and nothing on screen to say why.
                guard frame != nil else {
                    onExportRefused(
                        "`export as \(asked.format)` NOT WRITTEN — the "
                        + "renderer produced no frame at \(width)x\(height). "
                        + "Nothing was saved.")
                    return
                }
                // **`with shadows`, which the app accepted and dropped.**
                //
                // It routes to tier C, which path-traces, and the app had
                // no tier C at all: `reportUnrunVerbs` covers VERBS, and
                // `show … with shadows` is a `show`, so nothing noticed
                // the modifier it could not honour. The figure came out
                // without shadows and said nothing — v1.1 item 4,
                // delivered and accepted on the strength of the CLI.
                //
                // On the export, like the other passes: a path trace is
                // seconds of work, not a frame of it.
                if TracedFigure.wanted(sceneState), let st = engine.scene {
                    do {
                        let traced = try TracedFigure.render(
                            scene: sceneState, state: st,
                            renderer: engine.renderer,
                            camera: exportCamera,
                            // **NEVER RE-FRAMED.** `exportCamera` is the
                            // camera on screen: the user dragged, zoomed
                            // and typed it there, and §9's promise is
                            // that the export is what the viewport
                            // shows. Re-framing it threw a zoom away and
                            // left the scale bar describing the view the
                            // reader did not get.
                            reframe: false,
                            width: width, height: height,
                            // The same ground the raster branch below
                            // clears to. Omitted, this traced a white
                            // page for a dark viewport — §9's promise is
                            // that the export is what the viewport shows,
                            // and the background is the first thing a
                            // reader sees of it.
                            // The export is what the viewport shows, and
                            // that now includes which lighting the script
                            // asked for. See `TracedFigure.lighting`.
                            lighting: TracedFigure.lighting(sceneState),
                            background: SIMD3(g.r, g.g, g.b))
                        frame = traced.frame
                        // Both counts, for the reason the CLI states:
                        // a traced cartoon has no atoms in it.
                        var what = "\(traced.atoms) atoms"
                        if traced.triangles > 0 {
                            what = traced.atoms > 0
                                ? "\(traced.atoms) atoms and "
                                  + "\(traced.triangles) ribbon triangles"
                                : "\(traced.triangles) ribbon triangles"
                        }
                        let how = TracedFigure.lighting(sceneState)
                            == .ambientOnly
                            ? "with ambient occlusion" : "with shadows"
                        onExportRefused("Path traced: \(what) \(how).")
                    } catch {
                        // REFUSED WITH THE REASON, and the figure is
                        // still written — without shadows, which is what
                        // the user gets and therefore what they must be
                        // told. A cartoon is the commonest figure in the
                        // tool, so the commonest way to ask for shadows
                        // is the one tier C cannot draw.
                        onExportRefused("Shadows not applied: \(error)")
                    }
                }

                // **TRANSPARENCY, which the app never composed.**
                //
                // `show the protein as cartoon in light grey, 60%
                // transparent` is the first example in the App Store
                // description. It parsed, round-tripped, wrote a card,
                // and the figure came out byte-identical with and
                // without it. `gawp-cli` has composed it since task 4.12
                // and the composition lived in a loop no other caller
                // could reach.
                //
                // On the export and not the viewport, for the same
                // reason as the pen passes: it renders TWO more scenes
                // and blends them, which is work a 120 Hz drawable path
                // cannot do per frame.
                if let f = frame, let s = structure {
                    let composed = TransparentFigure.compose(
                        f, scene: sceneState, structure: s,
                        device: engine.renderer.device,
                        renderer: engine.renderer, camera: exportCamera,
                        width: width, height: height,
                        clear: MTLClearColorMake(Double(g.r), Double(g.g),
                                                 Double(g.b), 1),
                        material: Self.figureMaterial(sceneState))
                    frame = composed.frame
                    transparentLayers = composed.layers
                }
            }
            // **A DESTINATION THE HARNESS CAN GIVE, so this function can
            // be RUN.**
            //
            // Everything above is the app's own ⌘E — a different code path
            // from `writeScriptFigure`, which is what `--out` and
            // `gawp-cli` use — and it ends in a modal save panel, so no
            // unattended run has ever reached it. That is why three defects
            // lived here at once until they were read rather than measured:
            // the surface that exported as an empty picture, the stated
            // ground the file ignored, and every failure message going to a
            // card stack nothing renders. Fable counted the absence of a
            // test as its own finding, and it was the right call.
            //
            // `--exportto <path>` skips the panel and nothing else. A
            // sandboxed app can write where the user picked or inside its
            // own container, so the harness passes a container path; the
            // panel is still what makes any other destination writable,
            // which is why this is a destination and not a mode.
            let url: URL
            if let given = HarnessExport.destination() {
                url = given
            } else {
                let panel = NSSavePanel()
                // THE PANEL OFFERS THE FORMAT THE SCRIPT ASKED FOR.
                // Hard-coded to PDF for everything that was not a raster,
                // which was right while PDF was the only vector container
                // and would have saved an SVG figure under a `.pdf` name.
                panel.allowedContentTypes = container.map {
                    $0 == .png ? [UTType.png] : [UTType.tiff]
                } ?? [vector == .svg ? UTType.svg : UTType.pdf]
                panel.nameFieldStringValue =
                    (structure?.id ?? "figure") + "."
                    + (container?.rawValue ?? vector?.rawValue ?? "pdf")
                panel.message = "Export at \(width) px, "
                    + "\(asked.preset.minimumDPI) dpi — "
                    + asked.preset.rawValue
                guard panel.runModal() == .OK, let picked = panel.url else {
                    return
                }
                // The SAVE PANEL is what makes the destination writable: a
                // sandboxed app has no path of its own, and the entitlement
                // covers only what the user picked here.
                url = picked
            }
            // PLACED ONCE, for whichever path runs: the same projection
            // the viewport overlay uses, so the file and the screen agree
            // about where a measurement is.
            let placed = structure.map {
                MeasurementLines.place(
                    measurements, in: $0, camera: exportCamera,
                    aspect: Float(width) / Float(max(height, 1)))
            } ?? []
            let halfHeight = Double(engine.camera.distance)
                * tan(Double(engine.camera.fieldOfView) * .pi / 360)
            let perAngstrom = halfHeight > 0
                ? Double(height) / (2 * halfHeight)
                    * 72 / Double(asked.preset.minimumDPI) : 0
            if let container, let frame {
                let pen: (inked: Int, screened: Int, flattened: Int,
                          softened: Int, edged: Int, illegiblePoints: Double?)
                do {
                    pen = try Self.write(frame, legend: engine.legend,
                                         script: sceneState.script,
                                         preset: asked.preset,
                                         container: container,
                                         measurements: placed,
                                         pointsPerAngstrom: perAngstrom,
                                         ground: g, to: url)
                } catch {
                    // The write failed and the user is told, rather than
                    // being told the opposite. See the `writePNG` call.
                    onExportRefused(
                        "`export as \(asked.format)` NOT WRITTEN — "
                        + "\(url.lastPathComponent) could not be written: "
                        + "\(error)")
                    return
                }
                // SAID OUT LOUD, because these run on export only: the
                // live path never reads its depth buffer back, so the
                // viewport cannot show them and a user comparing the two
                // deserves to know why they differ.
                // THE LEGIBILITY WARNING COMES FIRST, because it is the
                // one that costs money to ignore.
                if let pt = pen.illegiblePoints {
                    onExportRefused(String(
                        format: "The legend prints at %.1f pt in this "
                        + "preset, below the %.1f pt floor a reader can "
                        + "resolve. The figure was written; its labels "
                        + "will not be readable at %@ width.",
                        pt, TypeLegibility.minimumPoints,
                        asked.preset.rawValue))
                }
                // WHAT WAS BLENDED, AND WHAT COULD NOT BE. A selection
                // that resolved to nothing, and the case this
                // composition cannot do correctly, both say so.
                for layer in transparentLayers {
                    if layer.blendedPixels == 0 {
                        onExportRefused(String(
                            format: "`%@` at %.0f%% transparent selects "
                            + "nothing, so nothing was blended.",
                            layer.selection, layer.fraction * 100))
                    } else if layer.needsOIT {
                        onExportRefused(String(
                            format: "`%@` blended at %.0f%% over %d "
                            + "pixels. More than one transparent "
                            + "selection needs order-independent "
                            + "blending, which this does not do: the "
                            + "result is correct for one layer only.",
                            layer.selection, layer.fraction * 100,
                            layer.blendedPixels))
                    }
                }
                if pen.inked > 0 || pen.screened > 0 || pen.flattened > 0
                    || pen.softened > 0 || pen.edged > 0 {
                    onExportRefused(
                        "Pen passes applied to the exported figure: "
                        + (pen.inked > 0 ? "\(pen.inked) hatched " : "")
                        + (pen.screened > 0 ? "\(pen.screened) screened " : "")
                        + (pen.flattened > 0 ? "\(pen.flattened) flattened " : "")
                        + (pen.softened > 0 ? "\(pen.softened) softened " : "")
                        + (pen.edged > 0 ? "\(pen.edged) outlined " : "")
                        + "pixels. These run at export; the viewport does "
                        + "not show them.")
                }
            } else {
                Self.writeVector(engine: engine, script: sceneState.script,
                                 preset: asked.preset, ground: g,
                                 pixelWidth: width, pixelHeight: height,
                                 measurements: placed,
                                 container: vector ?? .pdf,
                                 to: url, say: onExportRefused)
            }
    }

    private func applySelection() {
        guard let engine, let s = structure else { return }
        // `selected`, NOT `lastSelection`: the latter is the antecedent a
        // pronoun refers back to and is set by every show, colour and hide,
        // so the halo lit the whole protein after `show the protein as
        // cartoon`. Measured 2026-11-22 while giving the cartoon its own
        // highlight, which made the same bug visible for the first time.
        // **THE MARGIN'S HOVER TAKES PRECEDENCE WHILE IT IS SET.**
        //
        // Hovering a script line lights the atoms that line affects, which
        // is how "why is this residue orange?" gets answered in one gesture.
        // Through the HALO rather than a scene rebuild: this writes indices
        // and returns, while `SceneRenderer.build` re-meshes ribbons and
        // sticks — work no pointer movement should ever trigger.
        //
        // A preview rather than a union, because a highlight showing two
        // different things at once answers neither question. Nil falls
        // straight back to the real selection, so leaving the margin
        // restores it.
        guard let key = engine.previewing ?? sceneState.selected,
              let sel = Self.resolveKey(key, sceneState, s)
        else {
            engine.geometry.write(selectedIndices: [Int]())
            onSelection(nil, "")
            return
        }
        var atoms: [Int] = []
        var residues: Set<Int> = []
        for i in 0..<s.atomCount where sel.contains(i) {
            atoms.append(i)
            let r = Int(s.atoms.residueIndex[i])
            if r >= 0 { residues.insert(r) }
        }
        engine.geometry.write(selectedIndices: atoms)
        // Named in the grammar's own words when more than one residue is
        // involved — "4 residues" rather than four labels fighting for one
        // corner — and the atom count beside it, because that is the number
        // a user is about to put in a `measure` or a `colour`.
        if residues.count == 1, let r = residues.first {
            // **THE RESIDUE'S OWN NAME, not only its number.** Marc,
            // 2026-12-02: *"residue name in bottom panel should report the
            // residue name for example, 'Residue GLU 170 of chain E 9
            // atoms' for 1atp"*. `ResiduePhrase.reading` writes it; the
            // phrase the script selects BY is unchanged, and the line shows
            // this instead. See `OverlayLine.Selected.resolved`.
            onSelection(ResiduePhrase.reading(r, in: s)
                        ?? ViewportLabels.label(of: r, in: s),
                        "\(atoms.count) atoms"
                            + (Self.weightNote(of: r, in: s) ?? ""))
        } else if residues.isEmpty {
            onSelection(nil, "")
        } else {
            // **THE COUNT GOES IN THE LINE, NOT IN A CORNER.**
            //
            // The floating inspector kept "N residues" because the phrase
            // names the SELECTION and this counts what it RESOLVED to —
            // genuinely different, and worth saying. But it said it in the
            // TOP HALF of the viewport, and the overlay budget allows
            // nothing there: legend bottom-left, capsule bottom-centre,
            // scale bar bottom-right, and that is the whole list.
            //
            // So the one line carries both. `select residues 3 and 40 of
            // chain A` reads `2 residues · 12 atoms` beside its phrase,
            // which is the same two facts 1,900 pixels closer together and
            // one overlay fewer.
            // **NO NAME FOR A SET.** The first argument becomes the line's
            // SUBJECT when it is there, and `4 residues` is a count, not a
            // name: it would replace the script's own phrase with a number
            // and the reader would lose what was selected. The count is in
            // the detail below, where it belongs. See
            // `OverlayLine.Selected.resolved`.
            onSelection(nil,
                        "\(residues.count) residues · \(atoms.count) atoms")
        }
    }

    /// **WHAT A LIGAND WEIGHS, beside how many atoms it has.**
    ///
    /// Marc's ligand card wants `MW 488 · cLogP 3.3 · TPSA 107`, and the
    /// weight is the part that needs nothing fetched: every mmCIF that
    /// names a component states its formula and its weight, and GAWP read
    /// neither until 2026-12-02. This is the first surface to show it.
    ///
    /// **THE FILE'S OWN NUMBER FIRST.** `_chem_comp.formula_weight` is
    /// what the component's PDB page says and what a reader will compare
    /// against; `ChemicalFormula` is the fallback for a file that states
    /// no weight, and the two agree to 0.012 over the 219 components in
    /// the fixtures.
    ///
    /// Only for a NON-POLYMER residue. A weight on one residue of a chain
    /// is a fact about an amino acid rather than about the thing selected,
    /// and water is excluded because 18 Da said on every click is noise.
    static func weightNote(of residue: Int, in s: Structure) -> String? {
        guard residue >= 0, residue < s.residues.count else { return nil }
        let r = s.residues[residue]
        let id = r.compID.uppercased()
        guard !["HOH", "DOD", "WAT"].contains(id) else { return nil }
        guard s.entities[r.entityID]?.type != .polymer else { return nil }
        guard let component = s.components[r.compID] else { return nil }
        let weight = component.formulaWeight
            ?? component.formula.flatMap { ChemicalFormula($0)?.molecularWeight }
        guard let weight, weight > 0 else { return nil }
        return String(format: " · %.2f Da", weight)
    }

    /// Resolves a selection key the way `SceneRenderer` does.
    ///
    /// A key may be a NAME — `call the residues within 5 Å of the ligand "the
    /// pocket"` — and `scene.names` maps it back to the selection it stands
    /// for. Three new lookups (labels, the halo, the ribbon band) parsed the
    /// key directly, so a labelled or selected *named* selection resolved to
    /// nothing and **silently showed nothing**: no label, no halo, no band,
    /// and no sign that anything had been asked for.
    ///
    /// Shared rather than repeated, because three copies of this is three
    /// chances for one of them to stop matching what the renderer does, and
    /// the figure and the chrome would then disagree about what was selected.
    static func resolveKey(_ key: String, _ scene: SceneState,
                           _ s: Structure) -> Selection? {
        let text = scene.names[key] ?? key
        guard let object = try? Canon.parse("show \(text)").object else {
            return nil
        }
        return try? SelectionEngine(structure: s).resolve(object)
    }

    /// Which residues the script's `label` statements name.
    ///
    /// `SceneState.labelled` holds the selection strings; this resolves them
    /// through the same engine the renderer uses, so a label and the thing it
    /// labels can never disagree about what the selection meant.
    static func labelledResidues(_ scene: SceneState,
                                 _ structure: Structure?) -> [Int] {
        guard let s = structure, !scene.labelled.isEmpty else { return [] }
        var out: Set<Int> = []
        for key in scene.labelled {
            guard let sel = resolveKey(key, scene, s) else { continue }
            for i in 0..<s.atomCount where sel.contains(i) {
                let r = Int(s.atoms.residueIndex[i])
                if r >= 0 { out.insert(r) }
            }
        }
        return out.sorted()
    }

    /// Writes the rendered frame, OUTSIDE the view body — inlined, this put
    /// the body past what the Swift type checker will attempt.
    ///
    /// The save panel is what makes the destination writable: a sandboxed app
    /// has no path of its own, and the entitlement covers only what the user
    /// picked there.
    /// **THE FIGURE'S GROUND, NOT THE APP'S** (`STYLE.md` §7).
    ///
    /// ⌘E rendered with `theme.viewportGround` — grey 8% in dark mode, grey
    /// 97% in light — so the figure a user exported from the app came out on
    /// the app's chrome colour. The same scene through `gawp-cli` comes out
    /// on white, because the CLI reads `FigureAppearance`, which exists for
    /// this and whose own documentation calls the chrome *"not part of the
    /// figure, never exported"*. In dark mode the exported figure was
    /// near-black: not a background any journal asked for and not one the
    /// author chose.
    ///
    /// §7 states the promise — *"what you compose is what exports"* — and
    /// `FigureAppearance.isWYSIWYG` is that promise as a checkable property.
    /// It was true of the model and false of the app. So the VIEWPORT shows
    /// the same ground once there is a figure in it; the chrome colour is
    /// what sits behind an empty canvas, which is the only time there is no
    /// figure to be true to.
    /// **The material the script asked for**, or §6's default.
    ///
    /// One material per figure in v1 and the LAST wins, which is exactly what
    /// `gawp-cli` does — a per-selection material needs a per-draw uniform.
    /// The app passed none at all, so `use the Glass style` and all eight
    /// materials parsed, wrote a card, and left the viewport matte.
    static func figureMaterial(_ scene: SceneState) -> GAWPStyle.Material {
        // `GAWPStyle.Material` in full: SwiftUI has a `Material`
        // of its own (the blur effects), and the bare name is
        // ambiguous in any file that imports both.
        scene.inOrder(scene.materials).last
            .flatMap { GAWPStyle.Material(rawValue: $0.value) } ?? .matte
    }

    static func figureGround(_ figure: FigureAppearance) -> Colour {
        figure.background == "white"
            ? Palette.grey(percent: 100) : Palette.grey(percent: 5)
    }

    /// **The app's export was a second-class figure.**
    ///
    /// It wrote the frame and nothing else: no legend, so a figure coloured
    /// by B-factor left the app with no scale and §4 rule ② broken in the
    /// file rather than on screen; and no provenance, so §7's promise — *"a
    /// reviewer can regenerate Figure 3 from the figure itself"* — held for
    /// `gawp-cli` output and not for the app's. The `Frame` overload of
    /// `writePNG` takes no `provenance:` argument at all, which is how the
    /// omission stayed invisible: there was no parameter to leave out.
    ///
    /// Both come from the same places the CLI takes them, so the two exports
    /// carry the same claims about the same scene.
    /// **The hybrid PDF, through the same writer `gawp-cli` uses.**
    ///
    /// Task 4b.5. `VectorFigure.write` is shared deliberately: this logic
    /// lived in the CLI and nowhere else, which is why the app exported PNG
    /// only and why the store description claimed a format the app could not
    /// produce. A second copy here would have been that defect again, and
    /// the two copies would have drifted exactly as the two exporters did.
    ///
    /// The engine keeps the whole `SceneGPUState` for this: a vector cartoon
    /// needs the ribbon's SAMPLES, and `RibbonMesh` has handed those to a
    /// `MTLBuffer` by the time anyone asks.
    ///
    /// ONE SAMPLE, because that is what the app's own raster export uses.
    /// Taking more here would make the PDF's raster layer quieter than the
    /// PNG beside it from the same scene, which is a difference no one asked
    /// for and nothing would have announced.
    /// The decoration words a script asks for.
    ///
    /// ONE COPY, because both export paths need it and they need to agree:
    /// the raster path to run the pen passes, the vector path to say that it
    /// cannot. A second copy here would be the thing `VectorFigure` was
    /// pulled out of this file to prevent.
    /// Whether a script asked for this decoration, article and all.
    ///
    /// `with a wash` arrives as `a wash`, so an equality test is false and
    /// the pass does nothing while the statement round-trips. The CLI makes
    /// the same match for the same reason.
    static func asked(_ word: String, in decorations: Set<String>) -> Bool {
        decorations.contains { $0 == word || $0.hasSuffix(" \(word)") }
    }

    static func decorationWords(in script: [String]) -> Set<String> {
        Set(script.compactMap { line -> [String]? in
            guard let st = try? Canon.parse(line) else { return nil }
            return st.modifiers.filter { $0.kind == .withDecoration }
                .compactMap { $0.operands.first }
        }.flatMap { $0 })
    }

    /// The three screen-space passes, in the order they would run.
    ///
    /// A PDF carries none of them: they re-express the tone of RENDERED
    /// PIXELS, and a hybrid PDF's cartoon is paths. `gawp-cli` announced
    /// 78,633 screened and 9,820 outlined pixels into a file that had
    /// neither until 2026-11-26; this is the same sentence on the same
    /// figure exported from the app.
    static let penPasses = ["hatching", "halftone", "flat colour", "wash",
                            "outlines"]

    static func writeVector(engine: Engine, script: [String],
                            preset: JournalPreset, ground: Colour,
                            pixelWidth: Int, pixelHeight: Int,
                            measurements: [MeasurementLines.Placed],
                            container: FigureContainer,
                            to url: URL,
                            say: (String) -> Void) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let state = engine.scene else {
            say("There is no scene to export yet.")
            return
        }
        let record = script.isEmpty ? nil : FigureProvenance(
            script: script.joined(separator: "\n"),
            stamp: ScriptStamp(locale: .enGB, authoredWith: nil),
            application: "GAWP", created: Date(),
            // **PIXELS YES, PRESET NO**, and the distinction is the point.
            // The preset in scope here sets the physical WIDTH in
            // millimetres; the HEIGHT comes from the window. So the shape
            // is not the preset's shape, and recording the preset would
            // have `regenerate` restore an aspect this figure never had —
            // the same wrong answer as the literal it replaces, arrived at
            // more politely.
            canvas: .init(pixelWidth: pixelWidth, pixelHeight: pixelHeight,
                          dpi: Int((Double(pixelWidth)
                                    / (Double(preset.widthMillimetres)
                                       / 25.4)).rounded())))
        // The shift that centres the figure under the chrome has no meaning
        // in a file, and neither does the room the framing leaves for a
        // turn: see `Camera.asStill`. This was its own copy of the shift
        // line and would have taken the first correction and not the
        // second — a PDF would have come out a fifth smaller than the PNG
        // beside it.
        let camera = Self.still(engine.camera, in: engine)
        do {
            let layers = try VectorFigure.write(
                state: state, camera: camera,
                renderer: engine.renderer,
                pixelWidth: pixelWidth, pixelHeight: pixelHeight,
                widthMillimetres: Double(preset.widthMillimetres),
                ground: ground,
                samples: ExportSampling.settle, provenance: record,
                measurements: measurements,
                container: container, to: url.path)
            // WHAT THE FIGURE IS MADE OF, said out loud, because "vector" is
            // the claim a journal is being given and the honest answer is
            // sometimes "mostly". The CLI prints this same count.
            say("Wrote \(layers.cartoonFacets) cartoon facets"
                + (layers.surfaceFacets == 0 ? ""
                   : ", \(layers.surfaceFacets) surface facets")
                + (layers.legendText ? ", legend text" : "")
                + (layers.rasterAtoms.map {
                      " · raster layer: \($0) atoms"
                   } ?? " · no raster layer: this figure is entirely vector"))
            // AND WHAT IT IS NOT MADE OF. The same honesty, one step
            // further: a decoration that cannot survive this format is
            // worth a sentence, or the user reads the facet count as
            // confirmation that everything they asked for is in the file.
            let asked = Self.decorationWords(in: script)
            let dropped = Self.penPasses
                .filter { Self.asked($0, in: asked) }
            if !dropped.isEmpty {
                // NAMED, NOT ASSUMED. The sentence said "a PDF" whatever
                // was being written, and an SVG export would have been
                // told about a format it was not asking for.
                // **THE PHRASE IS NOT SPLIT ACROSS TWO LITERALS.**
                // `AppSurfaceTests` is a source-text check — the only kind
                // available against an executable target no test bundle can
                // import — so a sentence broken mid-phrase for line width
                // is a sentence its guard cannot find.
                say("\(dropped.joined(separator: ", ")) not applied: "
                    + "\(container.rawValue.uppercased()) "
                    + "carries vector paths and a screen-space pass has "
                    + "none. Export to .png for it.")
            }
        } catch {
            // A FAILED EXPORT IS NOT A SILENT ONE. The raster path above
            // uses `try?` and that is already one swallowed error too many
            // in this file's history.
            say("The \(container.rawValue.uppercased()) could not be "
                + "written: \(error)")
        }
    }

    /// Returns what the pen passes drew, so the caller can say it. A figure
    /// that silently gained 40,000 inked pixels is a figure the user cannot
    /// tell apart from one where `with hatching` did nothing.
    @discardableResult
    static func write(_ frame: ImpostorRenderer.Frame, legend: Legend?,
                      // `throws`, because the write can fail. See the call
                      // to `RasterExport.writePNG` at the end of this body.
                      script: [String], preset: JournalPreset,
                      container: RasterExport.Container,
                      // **THE FIGURE'S OWN FURNITURE, and no default on
                      // either.** `FigureFurniture` was written for the
                      // 2026-11-25 release and reached `gawp-cli` alone, so
                      // a figure exported FROM THE APP carried neither the
                      // measurement it was made to show nor a scale bar --
                      // including the PNG, where the CLI has drawn both
                      // since the day the file was written. A default here
                      // is how it would happen again.
                      measurements: [MeasurementLines.Placed],
                      pointsPerAngstrom: Double, ground: Colour,
                      to url: URL)
        throws -> (inked: Int, screened: Int, flattened: Int, softened: Int,
                   edged: Int, illegiblePoints: Double?) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let dpi = preset.minimumDPI
        var pixels = frame.colour
        // **§3'S PEN PASSES, which the app never ran.**
        //
        // `with outlines` and `with hatching` parsed, round-tripped and wrote
        // a card, and `OutlinePass` and `HatchPass` were referenced by
        // `gawp-cli` and by nothing in the app — two of v1.1's seven
        // headline items, delivered and accepted on the strength of the CLI.
        //
        // They run HERE rather than per frame because both read the depth
        // buffer back on the CPU, which the live path never does: it draws
        // straight into a `CAMetalDrawable` and reading it back every frame
        // would cost the 120 Hz §7.1 asks for. So the figure that leaves the
        // app carries them and the viewport does not, which is a real gap in
        // §7's "what you compose is what exports" and is stated rather than
        // hidden — the card below says so every time it happens.
        //
        // ORDER MATTERS: hatching, then outlines. An outline is the
        // subject's edge at a flat ink value, and hatching drawn afterwards
        // reads that ink as deep interior shade and re-inks the line it has
        // just been given. It is also how the idiom works on paper: the pen
        // goes round the shape, then fills it.
        //
        // **THIS COMMENT USED TO CITE "THE CLI'S" ORDER AS ITS AUTHORITY,
        // and the CLI ran them the other way round** — for as long as both
        // passes have existed, under a comment of its own saying the
        // opposite. 1ubq as a toon cartoon with both: 33,569 inked pixels
        // the wrong way against 28,549 the right way, the extra 5,020 being
        // half of the figure's 9,987 outline pixels hatched over, and 1.20%
        // of the figure different. The guard read this file alone, which is
        // why three statements of one rule could disagree.
        let decorations = Self.decorationWords(in: script)
        var inked = 0, screened = 0, flattened = 0, softened = 0, edged = 0
        var illegiblePoints: Double?
        //
        // BOTH INTERIOR PASSES RE-EXPRESS THE RENDERER'S SHADING, so the
        // tone is taken before either runs. Screening out of a buffer
        // hatching has drawn into would halftone the hatch lines as shade.
        let shading = Self.penPasses
            .filter { $0 != "outlines" && Self.asked($0, in: decorations) }
            .count > 1 ? pixels : nil
        if Self.asked("hatching", in: decorations) {
            inked = HatchPass.apply(to: &pixels, depth: frame.depth,
                                    width: frame.width, height: frame.height,
                                    dpi: dpi)
        }
        if Self.asked("halftone", in: decorations) {
            // COUNTED APART FROM THE HATCHING, because the card below names
            // what it counts. Folded into one number it would report
            // screened pixels as hatched ones -- a sentence that is wrong
            // about the figure it is describing.
            screened = HalftonePass.apply(to: &pixels, depth: frame.depth,
                                          width: frame.width,
                                          height: frame.height,
                                          dpi: dpi, source: shading)
        }
        if Self.asked("flat colour", in: decorations) {
            flattened = FlatColourPass.apply(to: &pixels, depth: frame.depth,
                                             width: frame.width,
                                             height: frame.height,
                                             source: shading)
        }
        if Self.asked("wash", in: decorations) {
            softened = WashPass.apply(to: &pixels, depth: frame.depth,
                                      width: frame.width,
                                      height: frame.height,
                                      dpi: dpi, source: shading)
        }
        if Self.asked("outlines", in: decorations) {
            edged = OutlinePass.apply(to: &pixels, depth: frame.depth,
                                      width: frame.width, height: frame.height)
        }
        // The furniture before the legend, so a legend box is never drawn
        // under a dashed rule -- the raster exporter's own order.
        MeasurementRenderer.draw(measurements, into: &pixels,
                                 width: frame.width, height: frame.height,
                                 points: 7, dpi: dpi, ground: ground)
        if pointsPerAngstrom > 0 {
            ScaleBarRenderer.draw(into: &pixels, width: frame.width,
                                  height: frame.height,
                                  pointsPerAngstrom: pointsPerAngstrom,
                                  points: 7, dpi: dpi, ground: ground)
        }
        if let legend, !legend.entries.isEmpty {
            // **AND IS THE TYPE ACTUALLY READABLE AT THAT SIZE?**
            //
            // `TypeLegibility` has answered this for `gawp-cli` since Phase 4
            // and was referenced by nothing in the app, so the app would
            // write a figure whose legend is below the 5 pt floor and say
            // nothing. That is the most expensive silent failure this
            // exporter can produce: the author finds out at proof stage, or
            // a referee does.
            //
            // Checked here rather than refused: the user asked for a figure
            // and gets one. What they also get is the sentence.
            let legibility = TypeLegibility(
                labelPoints: 7, preset: preset,
                composedWidthMillimetres: Double(preset.widthMillimetres))
            illegiblePoints = legibility.isLegible ? nil : legibility.finalPoints
            // 7 pt, the figure's own minimum — the same number the CLI
            // passes, because a legend below the legibility floor is a scale
            // a reader cannot read.
            // **AND THE FIGURE'S GROUND DECIDES ITS INK**, which this
            // passed as `false` whatever the figure said. The scale bar and
            // the measurement lines four lines above take `ground:` and
            // have since 2026-11-25; the legend beside them did not, so
            // `colour the background in black` gave a black figure with a
            // WHITE legend panel from the app and a dark one from
            // `gawp-cli`, which passes the real ground. Two callers, one
            // rule, one of them holding a constant.
            LegendRenderer.draw(legend, into: &pixels,
                                width: frame.width, height: frame.height,
                                points: 7, dpi: dpi,
                                dark: FigureInk.isDark(ground))
        }
        // §7: the script travels inside the figure. An empty script would be
        // a provenance block claiming a figure came from nothing, so a
        // figure with no statements carries none.
        let record = script.isEmpty ? nil : FigureProvenance(
            script: script.joined(separator: "\n"),
            stamp: ScriptStamp(locale: .enGB, authoredWith: nil),
            application: "GAWP", created: Date(),
            // **NO PRESET, AND THAT IS THE HONEST VALUE.** ⌘E exports at
            // the window's aspect, so no journal preset chose this shape;
            // recording one would tell `regenerate` to restore a canvas
            // the figure never had. The pixels are recorded, so a reader
            // can still see what the original was.
            canvas: .init(pixelWidth: frame.width,
                          pixelHeight: frame.height, dpi: dpi))
        // PROVENANCE ONLY WHERE THE CONTAINER CARRIES IT. TIFF has no
        // `iTXt`, so `Container.carriesProvenance` is false for it and a
        // TIFF figure is NOT regenerable. Passing the record anyway would
        // make the writer silently drop it, which is §7's promise failing
        // without saying so.
        // **THE WRITE IS NOT SWALLOWED.** This was `try?`, and the caller
        // goes on to say "The figure was written" and "Pen passes applied"
        // whatever happened — a disk that is full, a folder that vanished
        // between the save panel and the write, a path the sandbox will not
        // take. The user is told their figure exists and it does not, which
        // is R2's plausible wrong answer about the one thing they asked for.
        // Found in fable's end-to-end review, 2026-11-29.
        //
        // Thrown rather than reported here: this function knows what went
        // wrong and the caller knows how to tell the user.
        try RasterExport.writePNG(
            rgba: pixels, width: frame.width, height: frame.height,
            dpi: dpi, order: .bgra,
            provenance: (container == .png && (record?.keysFit(.png) ?? false))
                ? record : nil,
            container: container,
            to: url.path)
        return (inked, screened, flattened, softened, edged,
                illegiblePoints)
    }

    var body: some View {
        // **THE SNAPSHOT SUBSTITUTION, and why it is not a mock-up.**
        //
        // `ImageRenderer` cannot draw an `NSViewRepresentable`, so in a
        // `--storeshot` render the Metal canvas below comes out as macOS's
        // yellow field with a red prohibition sign. The app therefore had NO
        // WAY TO PRODUCE AN APP STORE SCREENSHOT, and the live listing has
        // none -- a macOS app cannot pass review that way.
        //
        // The image shown here is the REAL RENDERER'S OUTPUT, produced
        // moments earlier by the same `ImpostorRenderer` at the same
        // sampling the export path uses, on the same structure, with the
        // same load defaults. Compositing it into the real chrome gives a
        // picture of what the app looks like, not a drawing of what it
        // might. Nothing here is hand-made.
        if let engine {
            // THE SUBSTITUTION IS THE BASE OF THE CHAIN, NOT A BRANCH AROUND
            // IT. My first version returned a bare `Image` from its own
            // branch, which bypassed every `.overlay` attached below --
            // the status card, the legend, the scale bar, the Ramachandran
            // -- so the screenshot showed a figure in an empty window and
            // none of the furniture that makes it GAWP. Replacing only the
            // canvas keeps every modifier that follows.
            Group {
                if let shot = GAWPApp.snapshotFigure {
                    // `.fit`, NOT `.fill`. Filling scales the figure up
                    // until it covers its frame and the overflow spread over
                    // the workspace tab bar, so the store screenshot had no
                    // "Canvas" tab in it. The figure is rendered at the
                    // window's own aspect, so fitting crops nothing; the
                    // letterbox, where there is one, is the same near-black
                    // as the figure's ground.
                    // GROUND BEHIND IT, then the figure fitted on top.
                    //
                    // `.fill` covers the whole canvas but overflows, and the
                    // overflow spread across the workspace tab bar -- the
                    // store screenshot had no "Canvas" tab in it. `.fit`
                    // keeps it inside and letterboxes instead, which exposed
                    // the yellow placeholder at the left and right edges,
                    // because whatever sits behind the canvas is itself a
                    // representable `ImageRenderer` will not draw.
                    //
                    // So the letterbox is filled with the figure's OWN
                    // ground -- the same clear colour `storeFigure` renders
                    // against -- and the two edges become one continuous
                    // background rather than a seam.
                    ZStack {
                        Color(.sRGB, red: 10 / 255, green: 10 / 255,
                              blue: 11 / 255)
                        Image(decorative: shot, scale: 2)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    }
                    .clipped()
                } else {
                    MetalCanvas(host: engine.host, draw: { _, drawable in
                // The figure owns its background (`STYLE.md` §7). This
                // read `theme.viewportGround` under a comment claiming it
                // showed "the figure's ground, not the app's" — and the
                // theme's viewport ground IS the app's. Once there is a
                // figure, the viewport shows what will be exported; before
                // there is one, the chrome colour is all there is to show.
                // **DARK MODE KEEPS A DARK CANVAS UNTIL THE SCRIPT ASKS
                // FOR A GROUND.** Marc, 2026-11-28: "the dark mode has a
                // white canvas background; make it black."
                //
                // The rule above — the viewport shows what will be exported
                // — is right, and the white it was showing is a DEFAULT
                // nobody asked for: §4 wants a white ground for journals, so
                // a figure with no `colour the background` line exports
                // white. Showing that default over a dark app is the
                // complaint.
                //
                // So the default yields to the appearance and a STATED
                // ground does not: `colour the background in white` is a
                // decision about the figure and the viewport shows it, in
                // either appearance. WYSIWYG therefore holds for every
                // figure that says what its ground is, and the export is
                // untouched either way — `figureGround` still decides what
                // leaves the app.
                let g = engine.statedGround
                    ?? (structure == nil || theme.appearance == .dark
                        ? theme.viewportGround
                        : Self.figureGround(figureAppearance))
                // **A NEW GROUND IS A NEW PICTURE.** See
                // `Engine.tracedGround`: the samples carry the ground they
                // were traced against, so changing it has to throw them
                // away or the canvas keeps showing the old one.
                if engine.tracedGround != g {
                    engine.tracedGround = g
                    engine.accumulation?.reset()
                }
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
                // The drawable wait, read off the host that measured it.
                // Assignment rather than accumulation: the host holds the
                // worst since its last reset, so the last frame's copy is
                // the whole gesture's answer.
                FrameCounter.shared.drawableWaitWorst =
                    engine.host.worstDrawableWaitMs
                FrameCounter.shared.drawableWaitSlow =
                    engine.host.slowDrawableWaits
                FrameCounter.shared.drawableWaits =
                    engine.host.drawableWaitCount
                FrameCounter.shared.drawableWaitTotal =
                    engine.host.totalDrawableWaitMs
                // **ON EVERY EXIT, which is the whole point of `defer`
                // here.** The first version of this sat at the bottom of
                // the closure, and the traced path returns before it: so
                // "the worst single draw" read 0.0 ms through a drag in
                // which every one of 179 frames was traced. A reading of
                // zero from an instrument that was never reached looks
                // exactly like a frame that cost nothing.
                defer { FrameCounter.shared.tock() }
                // TIER B, only while settled and only until it has.
                //
                // Carrying on past the sample target spends GPU time on an
                // image that has stopped changing — §2 budgets ~250 ms for
                // this, not the rest of the session.
                // HOISTED out of the draw call below: inlined, the
                // expression put the body past what the Swift type checker
                // will attempt, which is the same limit this file already
                // hit when the export was inlined into the view.
                // **THE SPIN, ADVANCED BY ELAPSED TIME.**
                //
                // Not a fixed step per frame: that turns at whatever rate
                // the renderer happens to achieve, so the same script spins
                // at one speed on a cartoon and another on a capsid, and a
                // caption describing the rotation would be unreproducible.
                //
                // Orbiting RESETS the accumulator, which is correct and also
                // the reason a spinning figure stays on tier A: it is never
                // still, so there is nothing to settle.
                if let axis = spinAxis {
                    let now = Date().timeIntervalSinceReferenceDate
                    let dt = min(now - lastSpinTick, 0.25)
                    lastSpinTick = now
                    if dt > 0 {
                        let r = Spin.radians(forFrameOf: dt)
                        engine.camera.orbit(dx: axis.y * r + axis.z * r,
                                            dy: axis.x * r)
                        engine.accumulation?.reset()
                        FrameCounter.shared.degreesTurned +=
                            Double(r) * 180 / .pi
                    }
                }
                // Where the centre of the picture is. See
                // `ChromeInsets.apply(to:)` for why it is asked every frame.
                ChromeInsets.apply(to: engine)
                let liveMaterial = Self.figureMaterial(sceneState)
                // See `FrameCounter.cameraDistance`: the command bar needs
                // this to resolve `zoom in` into an absolute sentence.
                FrameCounter.shared.cameraDistance =
                    Double(engine.camera.distance)
                // See `FrameCounter.cameraTarget`: `pan left` resolves into
                // an absolute sentence and needs the basis to do it.
                FrameCounter.shared.cameraTarget = engine.camera.target
                // **AND WHERE THE EYE IS**, for `--movetest`: telling a
                // window that moved under a still camera from a camera that
                // turned needs the camera, and this block already carries
                // the rest of it. It goes here rather than into
                // `CentreProbe` because that probe is built inside the view
                // body, and one more closure there put the type checker
                // over its budget three statements away.
                // **THE SOFT COLOUR BOUNDARY, IN THE APP TOO.**
                //
                // `SurfaceBuilder.seamBand` packs a blend into `normal.w`
                // and `gawp-cli` switched it on around its surface layer.
                // Nothing in the app ever did, so the fix Marc asked for —
                // *"smoother transitions between colors, and not straight
                // line edge transitions"*, 2026-12-14 — was in exported
                // figures and NOT in the window he looked at. The repo's
                // commonest defect: wired into one path of four.
                //
                // Set for the WHOLE frame rather than around the raster
                // draw, because a settled viewport shows the TRACED frame
                // and that is the one he stops on. The first version wrapped
                // only the raster call and the boundary went hard the moment
                // the camera came to rest.
                //
                // Only when the surface is alone in the ribbon buffer: the
                // cartoon packs its pick id into that same channel, so a
                // surface over a cartoon is one draw, one uniform, and
                // cannot have both. The pick pass above zeroes it outright.
                engine.renderer.seamBand =
                    engine.scene?.surfaceInRibbon == true
                        ? InterleavedMesh.seamBand : 0
                FrameCounter.shared.cameraEye = engine.camera.eye
                FrameCounter.shared.canvasAtoms = engine.geometry.atomCount
                FrameCounter.shared.cameraRight = engine.camera.right
                FrameCounter.shared.cameraUp = engine.camera.up
                // Spelled out rather than inferred: with one more closure
                // in this function the type checker gave up on the one-line
                // form ("unable to type-check this expression in reasonable
                // time"), and an expression that compiles only while nothing
                // near it grows is a trap for the next edit.
                let halfAngle: Float = engine.camera.fieldOfView
                    * Float.pi / 360
                FrameCounter.shared.cameraHalfHeight =
                    engine.camera.distance * tan(halfAngle)
                // A traced figure needs far more samples than a rastered
                // one to stop being speckled: see `ExportSampling.liveTraced`.
                // **WHETHER IT WILL TRACE, not whether it was asked to.**
                //
                // A figure that asks for shadows and cannot have them — a
                // surface, or a GPU with no ray tracing — still rasters, and
                // a jittered raster is converged at 20. Keying the target
                // off the REQUEST alone sent those figures chasing 256
                // raster samples for an image that stopped improving at 20,
                // which is twelve times the GPU for nothing.
                // **ONE RULE, ASKED — NOT RE-IMPLEMENTED.** This was a
                // six-term conjunction repeating every check
                // `prepareTracer` makes, and because it GATED the call to
                // `prepareTracer`, a figure that could not be traced
                // silenced the only function that would have said so. 1HHO
                // opened with `with shadows` in its script and rastered
                // without a word. See `Engine.whyNotTraced`.
                let askedForShadows = TracedFigure.wanted(sceneState)
                let cannotTrace = askedForShadows
                    ? engine.whyNotTraced(scene: sceneState,
                                          state: engine.scene)
                    : nil
                let wantsTracing = askedForShadows && cannotTrace == nil
                FrameCounter.shared.wantsTracing = wantsTracing
                FrameCounter.shared.askedForShadows = askedForShadows
                // Before `settling` is read, which asks the accumulator.
                let cameraMoved = engine.cameraMovedSinceLastFrame()
                FrameCounter.shared.drawableWidth = drawable.texture.width
                let settleTarget = wantsTracing
                    ? ExportSampling.liveTraced : ExportSampling.settle
                let settling = engine.tier == .settled
                    && engine.accumulation?
                        .hasSettled(target: settleTarget) == false
                // **AND A TRACED FIGURE STAYS ON SCREEN ONCE IT IS DRAWN.**
                //
                // The traced branch below used to be gated on `settling`,
                // which is false the moment accumulation reaches its twenty
                // samples. So the figure traced, finished, and the very next
                // frame fell through to the rasteriser and painted over it —
                // for exactly twenty frames of every settle, which the gate
                // reported all along as "20 of 174 frames path traced live"
                // without anyone reading it as 154 frames of overwriting.
                //
                // Harmless while `with shadows` was something you asked for.
                // From the day it became the default it was EVERY load, and
                // from outside it looked like ray tracing not working at all:
                // a flash of the good figure, then the plain one.
                //
                // `.settled` is the whole condition now. Settling traces a
                // new sample; settled re-presents what is already there, so
                // holding the picture costs no sample a frame.
                // **A DRAG TRACES TOO, which it used not to.**
                //
                // The refusal here read "§2 budgets 8.3 ms for an
                // interactive frame and a traced sample does not fit in it",
                // and that was written when tier C drew only spheres. It is
                // no longer true: a scripted spin of 1ubq traces every frame
                // at 59.6 fps, 121° turned, because a spin leaves the tier
                // `.settled` and so was never subject to this test. A drag
                // calls `beginInteraction`, dropped to `.interactive`, and
                // got the rasteriser — which is why Marc could watch a
                // figure ray-trace while a script turned it and not while he
                // turned it himself.
                //
                // A moving frame cannot accumulate, so it is one sample and
                // therefore noise; `drawTraced` filters anything under
                // `denoiseBelow` through the à-trous denoiser the export
                // already uses. The budget is measured, not assumed: if a
                // traced drag misses it on a real figure, the number says so
                // rather than a comment.
                let tracingNow = engine.tier == .settled
                    || engine.tier == .interactive
                FrameCounter.shared.settledSamples =
                    engine.accumulation?.samples ?? 0
                // **LIVE TIER C.** When the script asks for shadows and the
                // camera has stopped, the settled tier refines by TRACING
                // rather than by jittered raster. Dragging stays raster:
                // §2 budgets 8.3 ms for an interactive frame and a traced
                // sample does not fit in it.
                if tracingNow, wantsTracing,
                   let st = engine.scene,
                   let acc = engine.accumulation,
                   engine.prepareTracer(scene: sceneState, state: st) {
                    if let tracer = engine.tracer {
                        // **THE ID BUFFER, REFRESHED ON THE FIRST STILL
                        // FRAME AND NEVER SHOWN.**
                        //
                        // Picking reads ids only the rasteriser writes, so
                        // a traced viewport rasters once per view. That
                        // frame used to be PRESENTED, on the argument that
                        // it "presents the same image the drag was already
                        // showing" — true while a drag rastered, and a
                        // one-frame flash of the plain figure between
                        // traced ones now that a drag traces.
                        //
                        // So it is drawn unpresented and the traced frame
                        // below covers the same drawable before it is
                        // shown. And only once the camera is STILL: ids for
                        // a view that will be gone next frame answer no
                        // click, and a raster pass per moving frame is cost
                        // a drag should not pay.
                        if engine.pickIDsStale, !cameraMoved {
                            engine.pickIDsStale = false
                            // **NEVER ON THIS PASS.** The band is read out
                            // of `normal.w`, which is also where the pick
                            // id lives; a pick frame drawn with it on
                            // answers no click. See the visible draw below.
                            let was = engine.renderer.seamBand
                            engine.renderer.seamBand = 0
                            defer { engine.renderer.seamBand = was }
                            try? engine.renderer.draw(
                                into: drawable, geometry: engine.geometry,
                                bonds: engine.bonds, ribbon: engine.ribbon,
                                instances: engine.selfInstances
                                    ?? engine.instances,
                                camera: engine.camera,
                                clear: MTLClearColorMake(Double(g.r),
                                                         Double(g.g),
                                                         Double(g.b), 1),
                                // NOT into the accumulator: a raster sample
                                // averaged into a traced mean is a different
                                // image blended with the one being refined.
                                accumulation: nil,
                                sampleIndex: 0,
                                surface: engine.surface?.field == nil
                                    ? nil : engine.surface,
                                surfaceUniforms: engine.surfaceUniforms,
                                colourVision: colourVision,
                                material: liveMaterial,
                                // The viewport's own copy of what the
                                // exports draw. Leaving it out here is how
                                // a 50% surface came to be solid on screen
                                // and correct in the file written from it.
                                transparent: engine.scene?.transparentSurface
                                    .map {
                                        ($0, engine.scene?.surfaceAlpha ?? 1)
                                    },
                                peers: engine.composed.map {
                                    ($0.state.geometry, $0.state.bonds,
                                     $0.state.ribbon, $0.instances)
                                },
                                present: false)
                        }
                        // **TRACE UNTIL IT HAS CONVERGED, ON EITHER TIER.**
                        //
                        // A moving camera resets the accumulator every
                        // frame (`cameraMovedSinceLastFrame`), so a drag is
                        // never converged and traces a new sample each
                        // frame; a hand that pauses mid-drag refines the
                        // view it paused on, and stops at the target like
                        // any settled figure rather than tracing for as
                        // long as the button is held.
                        let traceNewSample =
                            !acc.hasSettled(target: settleTarget)
                        if traceNewSample {
                            // **A STILL CAMERA TAKES SEVERAL SAMPLES A
                            // FRAME; A MOVING ONE TAKES ONE.**
                            //
                            // Measured on 1ATP: release to convergence
                            // was 3.70 s at one sample a frame, and the
                            // denoiser stops at eight — so about three
                            // and a half seconds of raw Monte Carlo
                            // refining in full view after the hand comes
                            // off. That is Marc's "shimmers/speckles
                            // after movement is stopped", and the
                            // constant's own comment called it "visibly
                            // improving throughout" as though that were
                            // the point.
                            //
                            // A dragged frame must still land inside a
                            // display interval, so it keeps one sample;
                            // a moving camera resets the accumulator
                            // every frame anyway, making a batch pure
                            // waste. Idle, nothing is waiting on the
                            // frame rate.
                            // **"DID THE CAMERA MOVE THIS FRAME", not
                            // "which tier".**
                            //
                            // The tier was the first test and it cost 83
                            // ms on a dragged frame: a drag does not hold
                            // `.interactive` between gesture events, so
                            // batched frames landed in the middle of one
                            // and the worst interval went from 17.7 ms to
                            // 83.3 ms. `cameraMoved` is read a few lines
                            // above from `cameraMovedSinceLastFrame`,
                            // which is the exact question — and it is the
                            // same call that resets the accumulator, so a
                            // frame that moved has nothing to batch into
                            // anyway.
                            let batch = engine.traceBatch(
                                limit: Self.idleTraceBatch)
                            // **SHOWN AT DOUBLINGS, NOT EVERY FRAME.**
                            // See `RefinementSteps`: the samples are taken
                            // at the same rate, and only the showing is
                            // thinned, which is what turns a second and a
                            // half of crawl into nine steps.
                            // **IS THE SCREEN SHOWING THIS VIEW?**
                            //
                            // Build 66 withheld every frame of a drag,
                            // because a moving camera resets the
                            // accumulator and 0 → 1 samples is under the
                            // grain floor. Marc: "structure is not
                            // rotating at all". The floor is right for a
                            // settling picture and wrong for a moving one,
                            // and the sample count cannot tell them apart:
                            // both arrive at 0 → 1.
                            //
                            // The camera of the last PRESENTED frame can.
                            // If it is not this camera, the screen holds a
                            // picture of somewhere the camera has left.
                            let viewChanged =
                                engine.lastShownCamera != engine.camera
                            // **AND WHILE A FADE IS RUNNING, every
                            // frame is presented.**
                            //
                            // `RefinementSteps` answers "is there a
                            // visibly better picture", which is the right
                            // question for starting a change and the
                            // wrong one for finishing it: a fade that
                            // advanced only at the next doubling would
                            // take its steps seconds apart and be the
                            // swap it exists to replace. See
                            // `ImpostorRenderer.fadeSeconds`.
            let refines = RefinementSteps.shows(
                                from: acc.samples,
                                to: acc.samples + batch,
                                viewChanged: viewChanged)
                            let shows = refines || engine.renderer.isFading
                            try? engine.renderer.drawTraced(
                                into: drawable, tracer: tracer,
                                camera: engine.camera, accumulation: acc,
                                sampleIndex: acc.samples,
                                background: SIMD3(g.r, g.g, g.b),
                                // **THE VIEWPORT IS THE THIRD PATH.**
                                // It never passed a lighting at all, so
                                // it was always three-point — and a
                                // figure that says `with ambient
                                // occlusion` would have been lit one way
                                // on screen and another in the file. See
                                // `TracedFigure.lighting`.
                                lighting: TracedFigure.lighting(sceneState),
                                // The outline is drawn from the raster's
                                // ids, which describe this view only once
                                // the pass above has refreshed them.
                                outline: !engine.pickIDsStale,
                                colourVision: colourVision,
                                samplesThisFrame: batch,
                                present: shows,
                                newPicture: refines)
                            FrameCounter.shared.tracedFrames += 1
                            FrameCounter.shared.tracedNewFrames += 1
                            // **A FADE FRAME IS NOT A REFINEMENT.**
                            //
                            // `refinementsShown` is what `--dragtest`
                            // counts to tell steps from a frame-by-frame
                            // crawl, and the first version of the fade
                            // made it count presents: 91 of them on 1UBQ,
                            // reported as a crawl. It was right to — by
                            // that number the two are identical. They are
                            // not the same thing, and the number has to
                            // say which it is looking at: how many
                            // different pictures were put up, not how many
                            // frames carried them.
                            if refines {
                                FrameCounter.shared.refinementsShown += 1
                                // What is on screen now, so the next frame
                                // can ask the same question.
                                engine.lastShownCamera = engine.camera
                            }
                            return
                        }
                        // Settled: show it again, trace nothing. If there is
                        // nothing accumulated to show, fall through and
                        // raster rather than present an empty drawable.
                        if (try? engine.renderer.presentTraced(
                                into: drawable, accumulation: acc,
                                outline: !engine.pickIDsStale,
                                colourVision: colourVision)) == true {
                            FrameCounter.shared.tracedFrames += 1
                            return
                        }
                    }
                }
                FrameCounter.shared.rasterFrames += 1
                // **THE SOFT COLOUR BOUNDARY, IN THE APP TOO.**
                //
                // `InterleavedMesh.seamBand` packs a blend into `normal.w`
                // and `gawp-cli` switched it on around the surface layer.
                // Nothing in the app ever did, so the fix Marc asked for —
                // *"smoother transitions between colors, and not straight
                // line edge transitions"*, 2026-12-14 — was in exported
                // figures and NOT in the window he looked at. The repo's
                // own commonest defect: wired into one path of four.
                //
                // Only when the surface is ALONE in the ribbon buffer. The
                // cartoon packs its pick ID into that same channel, so a
                // surface drawn over a cartoon shares one draw and one
                // uniform and cannot have both — and the pick pass above
                // never gets it at all, or a click would answer nothing.
                try? engine.renderer.draw(
                    into: drawable, geometry: engine.geometry,
                    bonds: engine.bonds, ribbon: engine.ribbon,
                    // The current member's own alignment, when it is the
                    // one that moved.
                    instances: engine.selfInstances ?? engine.instances,
                    camera: engine.camera,
                    clear: MTLClearColorMake(Double(g.r), Double(g.g),
                                             Double(g.b), 1),
                    accumulation: settling ? engine.accumulation : nil,
                    sampleIndex: engine.accumulation?.samples ?? 0,
                    surface: engine.surface?.field == nil ? nil
                                                          : engine.surface,
                    surfaceUniforms: engine.surfaceUniforms,
                    colourVision: colourVision,
                    material: liveMaterial,
                    transparent: engine.scene?.transparentSurface.map {
                        ($0, engine.scene?.surfaceAlpha ?? 1)
                    },
                    peers: engine.composed.map {
                        ($0.state.geometry, $0.state.bonds,
                         $0.state.ribbon, $0.instances)
                    })
                FrameCounter.shared.composedPeers = engine.composed.count
                FrameCounter.shared.composedAtoms = engine.composed
                    .reduce(0) { $0 + $1.state.geometry.atomCount }
                FrameCounter.shared.composedAligned = engine.composed
                    .filter { $0.instances != nil }.count
                    + (engine.selfInstances != nil ? 1 : 0)
            }, onClick: { px, py, adding in
                // **EXTRACTED, because this expression is where
                // the type checker gives up.** Adding one parameter
                // to `onClick` made the whole `MetalCanvas(...)`
                // call unsolvable in reasonable time, which this
                // file's own comments have warned about twice.
                handleViewportClick(px, py, adding: adding)
                    },
                    // **THE MOLECULE GETS A POINTER**, which is the one
                    // surface that had none: hover worked on the sequence
                    // rows and on margin lines, and the thing people spend
                    // the day pointing at reported nothing.
                    //
                    // The SAME pick the click uses, so pointing at an atom
                    // and clicking it cannot disagree about which residue
                    // it is — and the same sentence the sequence row uses,
                    // from `RibbonColumn.pointed(inChain:)`, so the two
                    // surfaces name a residue identically.
                    onPointerRest: { at in
                        InteractionTest.pointerRests += 1
                        // **ONE PICK, AND THE DIAGNOSTIC READS ITS
                        // RESULT.** An earlier version asked `pickLive` a
                        // second time to fill in `pointerWhyNot`, which is
                        // a 10 MB readback on every pointer rest for a
                        // string nobody reads outside the harness.
                        InteractionTest.pointerLastPixel = at
                        let hit = at.flatMap {
                            engine.renderer.pickLive(x: $0.0, y: $0.1)
                        }
                        InteractionTest.pointerWhyNot =
                            at == nil ? "the pointer left the canvas"
                            : structure == nil ? "no structure in this view"
                            : hit == nil
                              ? "the frame's id buffer says nothing is there"
                            : nil
                        guard at != nil, let s = structure, let atom = hit,
                              atom < s.atomCount else {
                            onPointed(nil)
                            engine.previewHover(nil)
                            return
                        }
                        InteractionTest.pointerFoundAtoms += 1
                        let r = Int(s.atoms.residueIndex[atom])
                        guard r >= 0, r < s.residueCount else {
                            onPointed(nil)
                            engine.previewHover(nil)
                            return
                        }
                        onPointed(Self.pointed(at: r, in: s))
                        // **AND THE RESIDUE LIGHTS UP**, which is the half
                        // Marc asked for and did not get. Pointing at an
                        // atom named it on the one line and changed nothing
                        // in the picture: measured on 2026-11-26, 0 canvas
                        // pixels. Hovering a margin line has lit the halo
                        // since the margin was built, through this same
                        // function — the viewport simply never called it.
                        //
                        // `previewHover` writes the halo and does NOT touch
                        // the selection, which is what makes it right here:
                        // the pointer crossing an atom is not a selection
                        // and must not read like one. Nil puts back whatever
                        // the script actually selected.
                        engine.previewHover(Self.residuePhrase(r, in: s))
                    },
                    // **THE WHEEL ZOOMS.** There was no `scrollWheel` in the
                    // whole of `Sources/`: the only way to change the
                    // camera's distance was the trackpad pinch, so on a Mac
                    // Studio with a mouse the viewport could not be zoomed
                    // at all. Through `Camera.zoom`, which is the same call
                    // the pinch makes and now moves the clip planes with it.
                    //
                    // **IT DROPS THE TIER NOW, like every other
                    // continuous gesture.** This said *"a wheel notch is a
                    // discrete event with no end to settle at"*, which was
                    // true of a MOUSE and never of a trackpad: the same
                    // `zoomBy` serves both, and a trackpad sends a
                    // continuous stream of precise deltas, several per
                    // displayed frame. `zoomBy` gives the scroll the end
                    // it was said not to have — the sentence is written
                    // once when it rests, and the tier settles there. See
                    // `zoomBy` and `--zoomtest`, which measured 1UBQ at
                    // 8.6 frames a second before this.
                    onZoom: { factor in zoomBy(factor, engine) })
                }
            }
            // **`.ignoresSafeArea` USED TO BE HERE, AND THAT WAS THE BUG.**
            //
            // Applied to the canvas alone it expands the canvas alone: the
            // Metal view gets the full 960 pt of the window while every
            // `.background` and `.overlay` attached after it is still laid
            // out in the 680 pt the `.safeAreaInset` margin leaves. An
            // overlay 680 wide, left-aligned over a 960-wide figure, draws
            // its centre at window x 340 while the figure's centre is at
            // x 480 — so everything drawn over the molecule landed 140 px
            // to the left of the molecule, which is half the 280 pt margin.
            //
            // Marc reported that as four separate defects on 2026-11-26:
            // displaced measurement lines, a lasso that selects what is
            // 140 px left of the loop, displaced ruler clicks and a figure
            // that pivots right of centre. `InteractionTest`'s
            // `oneViewportRectangle` measures the two rectangles against
            // each other and printed exactly that: `(140, 0)`.
            //
            // It now sits at the END of the chain, so the canvas, every
            // overlay and both gestures expand together and there is ONE
            // rectangle. The snapshot exception is unchanged and is still
            // the reason the modifier is conditional at all: a flat image
            // must stay inside the canvas or it spreads over the workspace
            // tab bar and the store screenshot stops looking like the app.
            .background(GeometryReader { geo in
                Color.clear
                    .onAppear {
                        viewSize = geo.size
                        InteractionTest.overlayFrame = geo.frame(in: .global)
                        ChromeInsets.apply()
                    }
                    .onChange(of: geo.size) { _, new in
                        viewSize = new
                        InteractionTest.overlayFrame = geo.frame(in: .global)
                        ChromeInsets.apply()
                    }
            })
            // AN EMPTY VIEWPORT SAYS WHAT TO DO WITH IT.
            //
            // Launched with nothing loaded, GAWP showed a bare ground and a
            // tool rail: no hint, no affordance, nothing to try. That reads
            // as a broken app rather than an empty one, and it is the first
            // thing both a tester and App Review see.
            //
            // It names the two doors that need no prior knowledge — the drop
            // and ⌘O — and goes away the moment anything is loaded. §7.1's
            // "nothing ever shows a spinner" is about not narrating work;
            // this narrates nothing, it just says where to start.
            .overlay {
                // NOT OVER A SNAPSHOT'S FIGURE. The hint is keyed on
                // `structure == nil`, and a `--storeshot` render has a
                // figure without a loaded `Structure` in view state -- so
                // "Drop a structure here" was printed across the middle of
                // the ubiquitin cartoon in the first store screenshot.
                // **HELP REPLACES THE SPLASH, and the figure too.**
                //
                // Marc, 2026-12-03: *"clicking this should replace the
                // splash screen with a single page of documentation …
                // also add the blue help link on the structure canvas in
                // the same position"*. So it is one page over the canvas
                // whether or not something is loaded, and `close` puts
                // back whatever it covered.
                //
                // Not in a snapshot: a store screenshot of the help page
                // is a screenshot of the wrong thing.
                if structure == nil, GAWPApp.snapshotFigure == nil {
                    SplashDoors(theme: theme, onStatement: onStatement)
                }
            }
            // DROP A STRUCTURE ON THE VIEWPORT.
            //
            // The gesture people try first, and the one that needs no menu,
            // no flag and no explanation in a demo. The panel and the Finder
            // double-click both end at the same channel, so a drop is a third
            // door into one room rather than a third loader.
            // ⌘E WRITES THE FIGURE.
            //
            // At the journal preset's own pixel width, NOT the viewport's.
            // A screen is ~110 dpi and a journal wants 300; exporting what is
            // on screen would hand someone a figure that fails the submission
            // check they will not run until the deadline. §9's raster line is
            // the whole reason that preset exists, so the app uses it rather
            // than inventing a size of its own.
            //
            // The chrome overlays cannot reach the file: they are SwiftUI
            // views over the canvas, while this renders the Metal scene. That
            // is the mechanism behind the claim, not a promise.
            // One line, so the body stays type-checkable. See
            // `performExport`.
            .onChange(of: requests.exportRequested) { _, wanted in
                performExport(wanted)
            }
            // **TURN IT THE RIGHT WAY UP** once KLIFS or GPCRdb has said
            // which end is which. The shell does the fetching and the
            // canvas owns the camera, so the two meet here.
            // **THE CAMERA FOLLOWS THE VISIBLE BOX.**
            //
            // The chrome's insets are measured a frame after the script is
            // first applied, so at load `applyCamera` framed `look at the
            // protein` against the whole window and the panels then covered
            // the overflow. Re-applying is safe because the script IS the
            // state: the walk starts from `home` and a drag's own `turn`,
            // `pan` and `zoom` are lines in it.
            //
            // Here and not in the shell because this is where the camera
            // is, which is the same reason `applyCamera` itself is here.
            .onChange(of: requests.chromeInsetsChanged) { _, _ in
                // **LABELLED BECAUSE IT WAS THE UNMEASURED ONE.** Five call
                // sites reach `applyCamera` and for a long time exactly one
                // of them was timed, so the harness printed `applyCamera:
                // 1.1 ms worst` while this site — which rebuilds a sphere
                // per atom and re-applies the whole script — was never on
                // the clock at all. On 6VXX that is 23,000 spheres.
                InteractionTest.timing("applyCamera refit on chrome insets") {
                    applyCamera(refit: true)
                }
            }
            .onChange(of: requests.reorientRequested) { _, w in
                performReorient(w)
            }
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                guard let p = providers.first else { return false }
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in FileRequests.shared.toOpen = url }
                }
                return true
            }
            // LABELS, WHERE THE RESIDUES ARE.
            //
            // Resolved when the SCRIPT changes, not per frame: resolving a
            // selection is a search over every atom, and the answer cannot
            // change from rotating the camera. Only the projection is
            // per-frame, and that is arithmetic on a handful of points.
            .overlay {
                if let structure, !labelled.isEmpty {
                    ViewportLabelOverlay(structure: structure,
                                         residues: labelled,
                                         camera: { engine.camera },
                                         theme: theme)
                }
            }
            // **THE RAMACHANDRAN, BESIDE THE MOLECULE.**
            //
            // Top-trailing, and it has the corner to itself now that the
            // inspector is gone: the bottom corners belong to the figure's
            // own furniture (legend, scale bar) and the bottom-centre to
            // the capsule and its line. A plot that landed on the legend
            // would recreate the complaint that started the v1.2 interface
            // pass.
            // **THE ANNOTATIONS, ON THE MOLECULE.** They recorded a frozen
            // assertion and added a lane to the sequence ribbon, and drew
            // nothing in the viewport — so the user's own claim about the
            // structure appeared only as a stripe a thousand pixels from the
            // thing it names. "annotations not displaying", exactly.
            .overlay {
                // **EVERY PAIR OF EVERY MEASUREMENT.** A hydrogen-bond
                // measurement is fifteen lines, not one, which is why
                // `MeasureResult` carries `pairs` and not a single value.
                if let structure, !measurements.isEmpty {
                    MeasurementOverlay(
                        structure: structure,
                        results: measurements,
                        camera: { engine.camera },
                        theme: theme)
                }
            }
            .overlay {
                if let structure, !assertions.isEmpty {
                    ViewportAnnotationOverlay(
                        structure: structure,
                        annotations: assertions,
                        camera: { engine.camera },
                        theme: theme)
                }
            }
            // **AND THE SITES, UNDER THE ASSERTIONS.** The user's own claim
            // wins the pixel where the two land together: a derived site is
            // what the file says and an assertion is what the author says,
            // and §2's layer ④ is explicit that the author's is the more
            // valuable of the two.
            .overlay {
                if let structure, !sites.isEmpty, siteMarkersVisible {
                    ViewportSiteOverlay(
                        structure: structure, sites: sites,
                        camera: { engine.camera }, theme: theme,
                        onStatement: onStatement)
                }
            }
            // **THE REVISION, NOT THE COUNT.** See `SceneState.revision`:
            // a change that deletes one line and adds another nets to zero,
            // and the canvas never heard about it.
            .onChange(of: sceneState.revision) { _, _ in
                // **A CAMERA SENTENCE CHANGES NO LABEL AND NO SELECTION.**
                // See `Engine.figureChanged`: this ran for every tenth of a
                // degree of every drag.
                guard engine.figureChanged(sceneState) else {
                    // **AND WHILE THE HAND IS ON THE FIGURE, THE HAND IS
                    // THE CAMERA.** `applyCamera` puts the camera where the
                    // script says, and mid-drag the script's sentence is
                    // the camera rounded to a tenth of a degree and snapped
                    // to a near axis: re-applying it pulled the view back
                    // onto that grid under the pointer, sixty times a
                    // second. The sentence is applied once, when the
                    // gesture ends and the tier settles, so the figure at
                    // rest is still exactly the one its script states.
                    if engine.tier != .interactive {
                        InteractionTest.timing("applyCamera") {
                            applyCamera()
                        }
                    }
                    return
                }
                labelled = Self.labelledResidues(sceneState, structure)
                applySelection()
                // **A STATEMENT THAT LANDS MID-GESTURE DOES NOT TAKE THE
                // FIGURE OUT OF THE HAND.** `applyCamera` rebuilds the
                // camera from the script, and while a drag, a pan or a
                // pinch is in progress the script's camera lines are the
                // ones from BEFORE it: they are written when the hand
                // stops. A model's answer or a computed result arriving
                // then would have thrown the view back to where the
                // gesture began. The baseline is still taken from the
                // script; where the eye is stays with the hand, and the
                // gesture's own sentence is written from there on release.
                let held = engine.tier == .interactive ? engine.camera : nil
                InteractionTest.timing("applyCamera on script change") {
                    applyCamera()
                }
                if let held {
                    engine.camera.orientation = held.orientation
                    engine.camera.target = held.target
                    engine.camera.distance = held.distance
                    engine.camera.nearPlane = held.nearPlane
                    engine.camera.farPlane = held.farPlane
                }
                // THE OTHER HALF OF THE INTERACTION. A click on the plot
                // writes a `select` line; a `select` line — however it was
                // written — fills the matching points. Both directions go
                // through the script, so neither can show a selection the
                // script does not have.
            }
            .onAppear {
                labelled = Self.labelledResidues(sceneState, structure)
            }
            // §2's scale bar, HERE rather than in the shell, because this is
            // the only view that holds a camera — and a scale bar without one
            // is the constant it used to be.
            // CLEARS THE FLOATING STRIP. The ribbon and the command bar
            // are drawn over the bottom of the panel now, so the figure's
            // own furniture sits above them rather than behind them — the
            // overlap that started this whole pass, in the other direction.
            // Trailing edge, below the midline: clear of the scale bar at
            // the bottom corner, of the legend at the other, and of the
            // margin, which is a `safeAreaInset` and so is not over the
            // canvas at all.
            .overlay(alignment: .trailing) {
                zoomControl(engine)
                    .padding(.trailing, trailingInset)
            }
            .overlay(alignment: .bottomTrailing) {
                // **NO BAR WITHOUT A STRUCTURE TO MEASURE.**
                //
                // Marc, 2026-12-03: *"remove the scale bar from the
                // splash screen; it should only show on the main canvas
                // when a structure is loaded"*. The bar is an overlay on
                // the canvas and the canvas is there before anything is
                // loaded, so the opening window carried `10 Å` beside
                // three doors and no molecule — a dimension of nothing.
                //
                // The same condition the splash itself uses, so the two
                // cannot disagree about whether a structure is open.
                // **AND NOT UNDER THE HELP PAGE.** Help covers the
                // canvas; a scale bar and a colour legend drawn over it
                // describe a figure the reader cannot see.
                if !requests.showingHelp,
                   structure != nil || GAWPApp.snapshotFigure != nil {
                GeometryReader { geo in
                    // **INSIDE A `TimelineView`, OR IT NEVER UPDATES.**
                    //
                    // Marc, 2026-11-25: *"the 10 Å marker should resize on
                    // zoom, so it matches the structure"*. `Shell.scaleBar`
                    // has computed the length from the camera since the day
                    // the fixed `10 Å` was removed, and the arithmetic is
                    // right — but `engine` is a plain `@State` CLASS, so
                    // mutating `engine.camera` publishes nothing and SwiftUI
                    // never re-evaluated this closure. The bar was computed
                    // once, at whatever zoom the structure loaded at, and
                    // then stood still.
                    //
                    // Which is the same dishonest bar as before, arrived at
                    // from the other direction: correct code, read once. The
                    // label overlay a few lines below has always been
                    // wrapped this way for exactly this reason, and the
                    // scale bar was not.
                    TimelineView(.animation) { _ in
                        ScaleBar(
                            theme: theme,
                            pointsPerAngstrom: Self.pointsPerAngstrom(
                                // The snapshot's figure was rendered with
                                // its own camera; describing any other one
                                // states a dimension the picture does not
                                // have.
                                GAWPApp.snapshotCamera ?? engine.camera,
                                height: geo.size.height)
                                // **AND THE SNAPSHOT'S FIGURE IS SCALED.**
                                //
                                // It is rendered at the WINDOW's size and
                                // then fitted into the canvas, which is
                                // narrower because the script margin takes
                                // a slice — so the picture on screen is
                                // smaller than the one the camera drew, by
                                // exactly this factor, and a bar that
                                // ignores it is wrong by the same.
                                //
                                // Measured: with the camera fixed and this
                                // missing, the bar read 5 Å where the
                                // figure made it 6.3.
                                * Self.snapshotFit(canvas: geo.size))
                    }
                }
                .padding(.bottom, bottomInset)
                // **AND CLEAR OF THE MARGIN**, or it is drawn under it. See
                // `trailingInset`: the canvas is full bleed and this
                // overlay is aligned to the WINDOW's trailing edge, so the
                // bar has been behind the script column since the margin
                // was docked. Not in a snapshot, where there is no margin
                // over the figure and the bar belongs at the figure's own
                // corner.
                .padding(.trailing,
                         GAWPApp.isRenderingSnapshot ? 0 : trailingInset)
                }
            }
            // **THERE IS NO "TURNING AT 70% RESOLUTION" NOTICE, because a
            // drag no longer drops resolution.** Marc, 2026-12-02: *"remove
            // text 'Turning at 17% resolution...'"* and *"use full
            // sharpened resolution while turning"*.
            //
            // The notice was right while the drop existed: R2 says a figure
            // that is softer than the one it settles into must say why. The
            // drop is gone, so the sentence has nothing to report and
            // keeping it would be furniture. See `Engine.beginInteraction`.
            // WHAT IS LOADED, AND WHAT IS WRONG WITH IT.
            // Its own view, because inlining it defeated the type checker.
            // THE PROVENANCE OVERLAY IS GONE; the context bar carries it.
            //
            // It named the structure, the method and the extent in the top
            // right while the badge named the structure in the top left and
            // the bar now names it again above both. Three places for one
            // fact, with nothing arbitrating the space between them and the
            // residue labels, which are drawn wherever residues project.
            // §9's model honesty is unchanged: the same facts are in the bar,
            // which is always visible rather than competing for a corner.
            // THE LEGEND IS CONTENT, so it takes the corner the exported
            // figure puts it in — and with the chip gone it has that corner
            // to itself.
            .overlay(alignment: .bottomLeading) {
                if let legend = engine.legend, !legend.entries.isEmpty,
                   !legend.isSelfEvident {
                    ViewportLegendOverlay(legend: legend, theme: theme)
                        .padding(.bottom, bottomInset)
                }
            }
            // THE CHIP IS GONE, AND SO IS THE INSPECTOR THAT REPLACED IT.
            //
            // A bottom-left chip lived here because the glass inspector was
            // modelled and never drawn. Drawing the inspector made the two
            // say one thing in two corners, which is the furniture §2
            // refuses, so the chip went. The inspector then said it twice
            // over with the one line, so it went too, on 2026-11-25. There
            // is now exactly one surface that names a selection, and it is
            // the line above the field the user types in.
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
            .contextMenu { viewportContextMenu }
            .highPriorityGesture(panGesture)
            .gesture(
                DragGesture()
                    .onChanged { v in
                        // CONTROL INSTRUMENT, temporary: counts arrivals so a
                        // failing interaction test can be told apart from an
                        // instrument that cannot deliver events.
                        InteractionTest.dragArrivals += 1
                        // **WHICH OF THE THREE THIS DRAG IS, DECIDED IN
                        // `DragRouting`.** The window's own strip drags the
                        // window (measured 2026-12-07: one hand was doing
                        // both); in lasso mode the drag draws a path rather
                        // than orbiting, which §2 asks for and which no
                        // drag did at all for a release; otherwise the
                        // camera turns, by an angle rather than by the
                        // points the gesture reports.
                        //
                        // Marc's ruling of 2026-12-16: the routing moves to
                        // a type a test can call, and this closure keeps
                        // the work whose ORDER is load-bearing for the
                        // frame budget. See `DragRouting`.
                        switch DragRouting.change(
                            tool: tool,
                            titleStripOwnsStart:
                                TitleStrip.owns(v.startLocation),
                            location: CGPoint(x: v.location.x,
                                              y: v.location.y),
                            translation: v.translation,
                            lastDrag: lastDrag
                        ) {
                        case .titleStrip:
                            return
                        case .lasso(let p):
                            lasso.append(p)
                            return
                        case .orbit(let dx, let dy):
                            // Drop to the interactive tier on the FIRST
                            // change, not on a separate began event:
                            // SwiftUI drags have no began, and waiting for
                            // the second frame is one frame of
                            // full-resolution work at exactly the moment
                            // the budget is tightest.
                            engine.beginInteraction()
                            engine.camera.orbit(dx: dx, dy: dy)
                            lastDrag = v.translation
                        }
                        // **THE SENTENCE IS WRITTEN WHEN THE HAND STOPS, not
                        // while it moves.** Marc's ruling of 2026-12-02,
                        // which reverses the one of 2026-11-25 ("replaced as
                        // the drag continues"). Each rewrite is a new
                        // `SceneState.revision` and SwiftUI re-evaluates the
                        // shell for it: on 1ATP that was 865 of 1230
                        // main-thread samples and a drag at 52 frames a
                        // second, against 59.9 with the write held back. A
                        // number that changes sixty times a second cannot
                        // be read, so the script is made right whenever it
                        // COULD be read: when the pointer rests for
                        // `dragPause`, and when the button comes up.
                        //
                        // Writing it less often WHILE MOVING was tried on
                        // 2026-12-01 and is worse than either: ten a second
                        // took 1UBQ from a 16.9 ms p95 to 32.5, because
                        // each write costs the frame it lands on.
                        scheduleDragSentence()
                    }
                    .onEnded { _ in
                        if DragRouting.ended(tool: tool) == .finishLasso {
                            finishLasso()
                            // One loop, then the pointer is a pointer
                            // again. `finishLasso` returns without a
                            // sentence when the path is too short to be
                            // a loop, and that still spends it: an
                            // accidental flick leaves the tool armed
                            // otherwise, which is the same trap.
                            onToolSpent()
                            return
                        }
                        lastDrag = .zero
                        // THE SENTENCE, now that the hand has let go. See
                        // `scheduleDragSentence`.
                        dragPauseWork?.cancel()
                        dragPauseWork = nil
                        // Where the hand left it, for `--dragtest`: what
                        // the sentence is about to be applied to.
                        InteractionTest.releasedOrientation =
                            engine.camera.orientation
                        // Both of these run on this actor between two
                        // presents, which is where an 82 ms INTERVAL can
                        // hide while every GPU pass is inside its budget.
                        InteractionTest.timing("writeDragSentence at the release") {
                            writeDragSentence()
                        }
                        InteractionTest.timing("settle at the release") {
                            engine.settle()
                        }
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
                        onCameraSentence(
                            "zoom the view to "
                            + "\(Self.coordinate(engine.camera.distance)) angstroms")
                    }
            )
            // **THE LASSO YOU CAN SEE.**
            //
            // The points have been accumulated into `lasso` and consumed by
            // `finishLasso` since the tool was wired, and NOTHING EVER DREW
            // THEM: measured on 2026-11-26, 0 canvas pixels changed between
            // the start of a loop and the middle of one with the button
            // still held. So the only feedback was the selection appearing
            // afterwards, and a loop that missed looked identical to a tool
            // that was not listening — which is what Marc reported as the
            // lasso not working, twice.
            //
            // Dashed, because it is a gesture in progress and not a mark on
            // the figure, and closed back to its start so the shape being
            // tested for containment is the shape on screen. It takes no
            // hits: the drag underneath it must keep receiving the mouse.
            .overlay {
                if tool == .lasso, lasso.count > 1 {
                    Path { path in
                        path.move(to: lasso[0])
                        for point in lasso.dropFirst() {
                            path.addLine(to: point)
                        }
                        path.closeSubpath()
                        // The overlay's own evidence that it ran. A view
                        // that is never composed draws nothing and says
                        // nothing, which is this project's commonest
                        // defect; the harness reads this rather than a
                        // substring in a file.
                        InteractionTest.lassoPathPoints = lasso.count
                    }
                    .stroke(style: StrokeStyle(lineWidth: 1.5,
                                               lineJoin: .round,
                                               dash: [5, 4]))
                    .foregroundStyle(swiftUIColour(theme.accent))
                    .allowsHitTesting(false)
                }
            }
            // **ONE RECTANGLE FOR THE FIGURE AND EVERYTHING OVER IT.** See
            // the long note where this modifier used to sit, above the
            // viewport's `.background`. Here it expands the composed view —
            // canvas, overlays and gestures together — so the space the GPU
            // draws into and the space the overlays are positioned in are
            // the same rectangle. `InteractionTest.oneViewportRectangle` is
            // the check; it fails if these ever diverge again.
            .ignoresSafeArea(edges: GAWPApp.snapshotFigure == nil ? .all : [])
            // THE LOADED STRUCTURE REACHES THE VIEWPORT.
            //
            // The load path set the badge and the ribbon and stopped there, so
            // a structure opened and the viewport stayed empty — the last link
            // in the chain, and invisible for the same reason as the rest: the
            // models were all correct.
            // **KEYED ON A REVISION, NOT ON THE STRUCTURE'S ID.** It was
            // `structure.map(\.id)`, and a mutation does not change the id —
            // 1CRN stays 1CRN with a tryptophan in it. So the viewport kept
            // the atoms it had: measured on the first end-to-end run of
            // `mutate`, the card reported the mutation, the atom count rose
            // from 327 to 334, and the figure went blank — `visible=0`,
            // because the visibility selection was sized for the structure
            // that had been replaced.
            //
            // A counter catches every case an id cannot: a mutation that
            // keeps the atom COUNT the same (leucine to isoleucine is four
            // atoms out and four in) would have defeated a count-based key
            // too.
            // **AND WHEN THE MAP ITSELF ARRIVES, 2026-12-12.**
            //
            // `show the electron density` fetches its map, so the bytes
            // land a second AFTER the statement ran. Bumping
            // `structureRevision` was not enough: both values change in
            // one transaction, and the `onChange` below runs against the
            // view instance from before the map was set — so it applied
            // `map: nil` and the viewport stayed empty under a status bar
            // reading "2mFo-DFc map for 1ATP from PDBe · 72×72×80 grid".
            //
            // Keyed on the map's own shape rather than on a counter, so it
            // cannot be bumped without the map having actually changed.
            .onChange(of: mapSignature) { _, _ in
                guard let structure else { return }
                engine.apply(sceneState, to: structure, map: map)
                onRendererNotice(engine.drainNotices())
                // **AND THE ROW'S COLOURS, like every other apply site.**
                // `SequenceRowColourTests` counts applies against pushes
                // and caught this one the hour it was written: a rebuild
                // that does not push leaves the sequence row showing the
                // colours of the figure before it.
                onRibbonColours(engine.scene?.ribbonResidueColours ?? [])
            }
            .onChange(of: structureRevision) { _, _ in
                if let structure {
                    engine.show(structure)
                    engine.peers = peers
                    engine.selfName = structureName
                    engine.apply(sceneState, to: structure, map: map)
                    engine.composePeers(sceneState, order: memberOrder,
                                        alignments: alignments,
                                        current: structureName)
                    onRendererNotice(engine.drainNotices())
                    // **THE ROW'S FIGURE COLOURS, PUSHED RATHER THAN
                    // READ.** See `onRibbonColours`: the sequence panel
                    // used to read them off `Engine.current`, a static
                    // SwiftUI does not observe, so a figure recoloured by
                    // a statement left the row showing the colours it had.
                    onRibbonColours(engine.scene?.ribbonResidueColours ?? [])
                    onRibbonScale(engine.scene?.scale)
                    // **AND THE SELECTION, which the rebuild has just
                    // dropped.** `engine.apply` replaces the geometry, and
                    // the selection's bits live in the geometry. Only the
                    // script's own `onChange` re-applied them, so a figure
                    // that ARRIVES with a `select` line in it — a saved
                    // script opened, a recovered session — had a selection
                    // in its script and no outline on screen. Found on
                    // 2026-12-01: the same script photographed with and
                    // without its `select` line differed by a ribbon tint
                    // and not one pink pixel.
                    applySelection()
                    // **AND THE CAMERA'S BASELINE, NOW THAT THERE IS ONE.**
                    //
                    // `applyCamera` restores `engine.home` and records
                    // `cameraBaseline` — the orientation a drag's sentence
                    // is measured from. It runs on a change to the script,
                    // and a load changes the script BEFORE `show` has
                    // framed the structure and set `home`, so the baseline
                    // was the unframed camera's.
                    //
                    // The first drag after a load then wrote the angle from
                    // THERE: measured 2026-11-26, three identical gestures
                    // turned 51.8°, 15.1° and 15.1°, and the first wrote
                    // `turn the view 71.8 degrees about the axis 0.314
                    // 0.576 -0.755` into the script — so the figure a
                    // reader regenerates was not the figure the author saw.
                    //
                    // Called here, after `show`, it is the framed
                    // orientation that becomes the zero.
                    InteractionTest.timing("applyCamera after show") {
                        applyCamera()
                    }
                    // The scene changed, so what was accumulated is of a
                    // different molecule.
                    engine.accumulation?.reset()
                } else {
                    // **AND WHEN THERE IS NO STRUCTURE, THE ENGINE IS
                    // TOLD.** See `Engine.forget`: without this the reset
                    // link put the splash back over the molecule it had
                    // just cleared, because nothing in this branch had
                    // ever run — `structure` had no route back to nil
                    // until the link gave it one.
                    engine.forget()
                    onRibbonColours([])
                    onRibbonScale(nil)
                    onRendererNotice(engine.drainNotices())
                }
            }
            // Every script line redraws. §1: nothing changes state without a
            // script line, and the converse has to hold too — a script line
            // that changed nothing visible would make the script a log rather
            // than the live state.
            // **THE REVISION, NOT THE COUNT.** See `SceneState.revision`:
            // a change that deletes one line and adds another nets to zero,
            // and the canvas never heard about it.
            .onChange(of: sceneState.revision) { _, _ in
                // **ONLY IF THE FIGURE CHANGED.** A drag's own sentence is
                // a revision too, and rebuilding the scene for it is what
                // made a rotation ten frames a second and untraced. See
                // `Engine.figureChanged`.
                if let structure, engine.figureChanged(sceneState) {
                    engine.peers = peers
                    engine.selfName = structureName
                    engine.apply(sceneState, to: structure, map: map)
                    engine.composePeers(sceneState, order: memberOrder,
                                        alignments: alignments,
                                        current: structureName)
                    onRendererNotice(engine.drainNotices())
                    // **THE ROW'S FIGURE COLOURS, PUSHED RATHER THAN
                    // READ.** See `onRibbonColours`: the sequence panel
                    // used to read them off `Engine.current`, a static
                    // SwiftUI does not observe, so a figure recoloured by
                    // a statement left the row showing the colours it had.
                    onRibbonColours(engine.scene?.ribbonResidueColours ?? [])
                    onRibbonScale(engine.scene?.scale)
                    // **AND THE SELECTION, which the rebuild has just
                    // dropped.** `engine.apply` replaces the geometry, and
                    // the selection's bits live in the geometry. Only the
                    // script's own `onChange` re-applied them, so a figure
                    // that ARRIVES with a `select` line in it — a saved
                    // script opened, a recovered session — had a selection
                    // in its script and no outline on screen. Found on
                    // 2026-12-01: the same script photographed with and
                    // without its `select` line differed by a ribbon tint
                    // and not one pink pixel.
                    applySelection()
                    engine.accumulation?.reset()
                }
            }
            .onAppear {
                // **THE MOUSE TEST, which is the one that was missing.**
                //
                // Here rather than in the shell because the camera it has to
                // read lives on this view's engine. Delayed so the window
                // and the structure both exist: hit-testing an empty window
                // would pass for the wrong reason, which is how this class
                // of defect hid for ten builds.
                if InteractionTest.requested {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        guard let w = NSApplication.shared.windows.first(
                                where: { $0.isVisible }) else {
                            print("FAIL no visible window to test"); exit(1)
                        }
                        InteractionTest.run(
                            window: w,
                            camera: { engine.camera },
                            // In DRAWABLE PIXELS, the space `pickLive`
                            // takes. The hover check needs somewhere the
                            // molecule actually IS: two test drags earlier
                            // leave the middle of the viewport empty, and a
                            // pointer over the background correctly
                            // previews nothing.
                            //
                            // **TOLERANCE 0, WHICH IS THE WHOLE POINT.** At
                            // the default ±4 px this answered "yes" for a
                            // background pixel within 4 px of the silhouette,
                            // and the harness aimed there — see
                            // `solidlyCovered` in `InteractionTest`. The
                            // question being asked is "does the figure cover
                            // THIS pixel", not "is it nearby".
                            atomAt: { x, y in
                                engine.renderer.pickLive(
                                    x: x, y: y, tolerance: 0) != nil
                            },
                            // See `InteractionTest.residueAt`: ⌘-clicking a
                            // residue that is already open CLOSES it, so the
                            // check needs two points that are two residues.
                            residueAt: { x, y in
                                // **THE MAP, NOT A CAPTURED STRUCTURE.**
                                // See `InteractionTest.residueOfAtom`: a
                                // closure made here captures `structure` as
                                // it is at launch, which is before the file
                                // has loaded.
                                // **THE TOLERANCE A CLICK USES.**
                                //
                                // This asked for 0 — the atom under that
                                // exact pixel — while a click calls
                                // `pickLive(x:y:)` and takes its default of
                                // 4, so the two answers differ wherever a
                                // residue's edge is within four pixels. A
                                // check that aims by this map and then
                                // clicks is then aiming at one residue and
                                // hitting another: on 2026-12-10 the
                                // ⌘-click check aimed at residue 56, the
                                // app opened 57, and the next click closed
                                // what the first had opened.
                                // **AND IT ANSWERS IN THE NUMBER A
                                // SENTENCE NAMES, not the index behind it.**
                                // `residueIndex` is 0-based; a click writes
                                // a select statement naming the residue's
                                // authSeqID, and every
                                // comparison the harness makes is against
                                // that line. Returning the index made the
                                // two differ by one on 1UBQ — enough for
                                // the ⌘-click check to aim at the residue
                                // it was trying to avoid. See
                                // `InteractionTest.residueNumber`.
                                guard let a = engine.renderer.pickLive(
                                        x: x, y: y),
                                      a < InteractionTest.residueOfAtom.count
                                else { return nil }
                                let index =
                                    Int(InteractionTest.residueOfAtom[a])
                                guard index >= 0,
                                      index < InteractionTest.residueNumber
                                          .count
                                else { return nil }
                                let number =
                                    InteractionTest.residueNumber[index]
                                return number < 0 ? nil : Int(number)
                            })
                        InteractionTest.figureCentre = {
                            engine.renderer.liveAtomCentroid()
                        }
                        InteractionTest.idBufferSize = {
                            engine.renderer.liveIDBufferSize
                                .map { ($0.width, $0.height) }
                        }
                        // **THROUGH THE APP'S OWN ZOOM, which writes the
                        // sentence.** This moved the camera directly, so
                        // `aZoomSurvivesTheNextStatement` was measuring
                        // whether an UNSENTENCED gesture survives a
                        // rebuild — the opposite of §1, and it passed only
                        // while no script in the run had a camera line in
                        // it. The wheel, the two buttons and the pinch all
                        // go through `zoomBy(_:_:)`; so does the harness
                        // now, and the check is about the thing the app
                        // actually does.
                        InteractionTest.zoomBy = { f in
                            zoomBy(f, engine)
                        }
                        InteractionTest.selectedAtoms = {
                            engine.geometry.selectedAtomIndices().count
                        }
                        // **THE GROUND, READ OFF THE PICTURE.** See
                        // `InteractionTest.theCanvasFollowsTheAppearance`:
                        // the defect it guards is a flag changing while
                        // the image does not, so nothing short of the
                        // image answers it. `liveGroundCorner` reads the
                        // tracer's own albedo guide, which carries the
                        // ground of the frame that was actually traced.
                        InteractionTest.canvasCorner = {
                            engine.renderer.liveGroundCorner()
                        }
                    }
                }
                if InteractionTest.dragTestSeconds != nil
                    || InteractionTest.moveTestRequested {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        // **WHERE THE PIVOT AND THE PICTURE ARE**, for
                        // `centreWhileTurning`. The pivot is the camera's
                        // answer and the centroid the frame's own.
                        InteractionTest.centreProbe = .init(
                            pivot: {
                                let size = engine.host.pointSize
                                guard size.width > 1, size.height > 1,
                                      let f = engine.camera.screenFraction(
                                        of: engine.camera.target,
                                        aspect: Float(size.width
                                                      / size.height))
                                else { return nil }
                                return CGPoint(
                                    x: CGFloat(f.x) * size.width,
                                    y: CGFloat(f.y) * size.height)
                            },
                            figure: {
                                let size = engine.host.pointSize
                                guard let c = engine.renderer
                                        .liveTracedCentroid() else { return nil }
                                return (CGPoint(
                                    x: c.x * size.width,
                                    y: c.y * size.height), c.count)
                            },
                            bounds: {
                                let size = engine.host.pointSize
                                guard let b = engine.renderer
                                        .liveTracedBounds() else { return nil }
                                return CGRect(
                                    x: b.minX * size.width,
                                    y: b.minY * size.height,
                                    width: (b.maxX - b.minX) * size.width,
                                    height: (b.maxY - b.minY) * size.height)
                            },
                            viewport: { engine.host.pointSize },
                            // **THE ONLY THING THAT CHANGES A DRAG'S
                            // RESOLUTION IS THIS.** Nothing in the app
                            // does any more (see `beginInteraction`), and
                            // the check it feeds is about what happens to
                            // the PICTURE when the drawable is re-sized
                            // under it — a defect worth a standing test
                            // whether or not the app ever does it.
                            holdScale: { scale in
                                engine.host.resolutionScale = CGFloat(
                                    scale ?? RenderTier.interactive
                                        .resolutionScale)
                            },
                            scale: { Double(engine.host.resolutionScale) },
                            resizes: {
                                (engine.host.resizeCalls,
                                 engine.host.resizeNoChange)
                            },
                            chrome: {
                                (Double(ChromeInsets.trailing),
                                 Double(ChromeInsets.bottom),
                                 Double(engine.camera.viewportShift.x),
                                 Double(engine.camera.viewportShift.y))
                            })
                        // **THE GRAIN CLOSURE IS ATTACHED AFTER THE
                        // LITERAL, not inside it.** Adding a tenth
                        // closure to `CentreProbe` where it is built cost
                        // a "cannot type-check this expression in
                        // reasonable time" 200 lines away, annotated or
                        // not — the third time this view body has done
                        // that. One assignment out here costs the
                        // compiler nothing.
                        InteractionTest.centreProbe?.grain = {
                            engine.renderer.shownGrain()
                        }
                        InteractionTest.saveShownFrame = {
                            engine.renderer.saveShownTraced(to: $0)
                        }
                        if let seconds = InteractionTest.dragTestSeconds {
                            InteractionTest.runDragTest(
                                seconds: seconds, camera: { engine.camera })
                        } else {
                            InteractionTest.runMoveTest()
                        }
                    }
                }
                // **`--resettest` NEEDS NO PROBE AND NO CAMERA.** It
                // clicks a link and reads three numbers, so it is started
                // on its own rather than inside the probe block above,
                // which exists to give the drag and move tests a view of
                // the traced frame.
                if InteractionTest.resetTestRequested {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                        InteractionTest.runResetTest()
                    }
                }
                // Same reasoning: a click on a drawing in a panel, read
                // back from the panel. No probe, no camera.
                if InteractionTest.ligandTestRequested {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                        InteractionTest.runLigandTest()
                    }
                }
                if let seconds = InteractionTest.zoomTestSeconds {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        InteractionTest.runZoomTest(
                            seconds: seconds, camera: { engine.camera })
                    }
                }
                if let n = stressAtoms {
                    engine.stress(atoms: n)
                } else if let structure {
                    engine.show(structure)
                    engine.peers = peers
                    engine.selfName = structureName
                    engine.apply(sceneState, to: structure, map: map)
                    engine.composePeers(sceneState, order: memberOrder,
                                        alignments: alignments,
                                        current: structureName)
                    onRendererNotice(engine.drainNotices())
                    // **THE ROW'S FIGURE COLOURS, PUSHED RATHER THAN
                    // READ.** See `onRibbonColours`: the sequence panel
                    // used to read them off `Engine.current`, a static
                    // SwiftUI does not observe, so a figure recoloured by
                    // a statement left the row showing the colours it had.
                    onRibbonColours(engine.scene?.ribbonResidueColours ?? [])
                    onRibbonScale(engine.scene?.scale)
                    // **AND THE SELECTION, which the rebuild has just
                    // dropped.** `engine.apply` replaces the geometry, and
                    // the selection's bits live in the geometry. Only the
                    // script's own `onChange` re-applied them, so a figure
                    // that ARRIVES with a `select` line in it — a saved
                    // script opened, a recovered session — had a selection
                    // in its script and no outline on screen. Found on
                    // 2026-12-01: the same script photographed with and
                    // without its `select` line differed by a ribbon tint
                    // and not one pink pixel.
                    applySelection()
                    // See the note at the other `show` call site.
                    InteractionTest.timing("applyCamera after selection") {
                        applyCamera()
                    }
                }
            }
            // **THE HELP PAGE GOES LAST, so it is on top of everything.**
            //
            // Marc, 2026-12-03: clicking `help` *"should replace the
            // splash screen"*, and over a loaded structure that means
            // replacing the figure too. It first sat beside the splash
            // near the top of this chain, where every overlay added after
            // it — the residue labels, the zoom buttons, the colour
            // legend, the Ramachandran inset — drew straight over the
            // documentation. The page was opaque and still had a molecule
            // written across it.
            //
            // Last in the chain rather than a guard on each of those: one
            // rule in one place, and a seventh overlay added tomorrow
            // cannot forget to hide itself.
            .overlay {
                if requests.showingAbout,
                   GAWPApp.snapshotFigure == nil {
                    AboutCard(theme: theme,
                              onClose: { requests.showingAbout = false })
                        .frame(maxWidth: .infinity, maxHeight: .infinity,
                               alignment: .center)
                } else if requests.showingHelp,
                          GAWPApp.snapshotFigure == nil {
                    HelpPage(theme: theme, onStatement: {
                        requests.showingHelp = false
                        onStatement($0)
                    }, onClose: { requests.showingHelp = false })
                } else if structure != nil, GAWPApp.snapshotFigure == nil {
                    canvasHelpLink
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
                    // Editing a statement in place must not change its face,
                    // or the card moves under the caret as you start to type.
                    .font(.system(size: CGFloat(TypeScale.size(.body))))
                    .foregroundStyle(swiftUIColour(theme.text))
            } else {
                // A card carries the same statement the margin carries, so it
                // is set the same way: proportional, with tabular digits so a
                // residue number keeps its column. The bindings below stay
                // monospaced — a provenance stamp is a record, not a sentence.
                Text(card.line)
                    .font(.system(size: CGFloat(TypeScale.size(.body))))
                    .monospacedDigit()
                    // §3: "Every line can be disabled. A disabled line stays
                    // in the file as a comment so the script remains a
                    // complete record."
                    .foregroundStyle(swiftUIColour(
                        card.enabled ? theme.text : theme.secondaryText))
                    .strikethrough(!card.enabled)
                    // SELECTABLE. Every line in this app was a plain `Text`,
                    // so a statement, a measurement, an error and a
                    // provenance stamp were all things a user could read and
                    // not copy. For an app whose entire claim is that the
                    // figure is a text file someone else can re-run, a script
                    // you cannot copy out is the claim failing at the last
                    // step.
                    //
                    // On the `Text` and not on the window: `.textSelection`
                    // makes text hit-testable, and the canvas overlays sit on
                    // top of the viewport's drag gestures.
                    .textSelection(.enabled)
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
        .glassSurface(theme)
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


/// §2: "Scale bar bottom right." A figure without one states no dimension, and
/// a reader cannot tell 10 Å from 100.
struct ScaleBar: View {
    let theme: Theme
    /// How many points one ångström covers on screen, from the camera.
    ///
    /// **THE BAR WAS A CONSTANT.** Six grid units wide, labelled a
    /// hard-coded `10 Å`, at every zoom level — and its own comment said so:
    /// *"fixed until the camera reports its scale"*. That is not a
    /// limitation, it is a measurement that is wrong at every zoom but one.
    /// A scale bar is the one piece of chrome whose entire job is to state a
    /// distance; one that states the wrong distance is worse than none,
    /// because a reader measures off it and believes the answer.
    let pointsPerAngstrom: Double

    /// **RECORDED SO THE RUN CAN BE JUDGED FROM OUTSIDE.**
    ///
    /// A view cannot fail a build, and this number is computed here — from
    /// the camera, the canvas and the snapshot's fit — so nowhere else
    /// knows it. `--storeshot` prints it and `scripts/scale-check.sh`
    /// compares it with the radius the scene was framed to: a bar three
    /// times too long makes the molecule three times too wide to fit the
    /// canvas it visibly fits in, which is checkable arithmetic rather
    /// than an opinion about a picture.
    private func record() -> some View {
        if GAWPApp.isRenderingSnapshot {
            GAWPApp.snapshotPointsPerAngstrom = pointsPerAngstrom
        }
        return EmptyView()
    }

    var body: some View {
        let bar = Shell.scaleBar(pointsPerAngstrom: pointsPerAngstrom)
        HStack(spacing: CGFloat(IconMetrics.gridUnit / 2)) {
            if bar.points > 0 {
                Rectangle()
                    .fill(swiftUIColour(theme.secondaryText))
                    .frame(width: CGFloat(bar.points), height: 1.6)
                Text(Shell.scaleBarLabel(bar.angstroms))
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    .monospacedDigit()
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: .bottomTrailing)
        .padding(CGFloat(IconMetrics.gridUnit * 2))
        .background(record())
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
    /// Chemistry, or the figure's own colours. Chrome either way.
    var colouring: SequenceColouring = .chemistry
    /// Palette index per RESIDUE, when mirroring the figure.
    var figureColours: [UInt8]?
    /// The ramp those indices point into. See the lookup in this view.
    var figureScale: Ramp?
    /// §9: "hover highlights; click selects; drag selects."
    ///
    /// `RibbonGesture` and `RibbonSpan` have carried the three since Phase 2,
    /// along with `statement(for:chain:)` to turn a span into a script line,
    /// and **the view had no gestures at all** — so the ribbon drew its
    /// tracks and linked to nothing. §9's whole claim is bidirectional
    /// linking; a ribbon that only renders is a picture of a sequence.
    var onGesture: (RibbonGesture) -> Void = { _ in }
    /// Columns the SCRIPT currently selects, from any route — including a
    /// click in the 3D view, which is the direction that did not exist.
    var selected: Set<Int> = []
    /// Columns the ⌥⌘F search matched. Outlined, never selected: a search
    /// is a question and a selection is an answer, and conflating them
    /// would put every keystroke of a query into the script.
    var outlined: Set<Int> = []
    /// **WHICH PART OF THE CHAIN IS ON SCREEN.** Nil means all of it,
    /// which is what a chain short enough to read whole gets.
    var window: SequenceWindow?
    /// A click or drag along the minimap, as a fraction of its width.
    /// **THE PANEL'S OWN HEADER, DRAWN INSIDE THE PANEL.**
    ///
    /// `AnyView` because the header belongs to `ShellView` — it drives
    /// `requests.sequenceColouring`, which this view only reads — and there
    /// is one call site. Making the whole view generic to carry one
    /// optional row would cost more than it buys.
    ///
    /// `nil` while `ImageRenderer` is drawing: the header is chrome, and the
    /// caller drops `headerHeight` from the frame under the same condition.
    var header: AnyView?

    /// What the header costs the panel: a segmented control is 24 pt, plus
    /// this stack's own 4 pt gap. The caller adds it to the panel's height,
    /// because that height is fixed there — and a fixed height with a new
    /// row inside it is how the whole-chain row came to be drawn clipped
    /// rather than absent, which is the mistake this constant exists to not
    /// repeat.
    static let headerHeight: CGFloat = 28

    var onScrub: (Double) -> Void = { _ in }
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

    /// The columns the panel is showing, which is what the rows draw and
    /// what a click is resolved against. Same expression as the row's own,
    /// because they have to be the same range or the panel hit tests a
    /// window the rows did not draw.
    private var shown: ClosedRange<Int> {
        window.map { $0.range } ?? 0...max(0, ribbon.columns.count - 1)
    }

    /// Which sequence column a point falls in.
    ///
    /// Through `SequenceRowGeometry`, which is also what draws the cells, the
    /// glyphs and the ruler. Four copies of this mapping is how clicking
    /// residue 50 came to select residue 81.
    /// **ONE ROW, NAMED, FOR THE HARNESS TO AIM AT.**
    ///
    /// Every track row has the same width and a different y, and the first
    /// version of this recorded whichever row drew last — the chain
    /// overview, which shows the WHOLE chain where the tracks show a window
    /// onto it. So the harness clicked a row that maps x to a different
    /// residue and reported the tracks as displaced by the ratio between
    /// the two mappings. The ruler is the row a user clicks to pick a
    /// residue, so it is the row the check aims at.
    private func recordForHarness(_ track: RibbonTrack,
                                  _ geo: GeometryProxy) {
        guard track == tracks.first else { return }
        InteractionTest.sequenceRow = geo.frame(in: .global)
        InteractionTest.sequenceShown = shown
    }

    private func column(at point: CGPoint, width: CGFloat) -> Int? {
        SequenceRowGeometry.column(atX: point.x, shown: shown,
                              columns: ribbon.columns.count, width: width)
    }

    /// **THE WHOLE CHAIN, AS THE LAST ROW.**
    ///
    /// It was a thin strip of residue colours ABOVE the ruler with the
    /// window outlined on it, and Marc had it out on 2026-11-25 — *"remove
    /// colored border above the ruler panel"* — because that is what it
    /// read as from outside: an unlabelled coloured band over the panel,
    /// present on a long chain and absent on a short one, with nothing
    /// saying what it was.
    ///
    /// Back the same day, on his instruction: *"Put it back, make it
    /// thicker, labelled and more annotated … maybe put it underneath all
    /// the other ruler items for consistency"*. So it is a ROW now, with a
    /// label in the same column as the others, a tooltip, twice the height,
    /// and at the bottom of the stack where a summary belongs.
    ///
    /// **WHAT IT SHOWS, which is the "more annotated" part.** The old strip
    /// drew per-residue chemistry, which at one pixel per residue across 350
    /// of them is noise — twelve hues averaging to mud. This draws what is
    /// legible at that scale and worth knowing before you go there:
    ///
    ///   - SECONDARY STRUCTURE as the band, in the same magenta and yellow
    ///     the `secondary` row uses, so the two are recognisably one chain.
    ///   - GAPS, where the file names a residue and does not place it, in
    ///     the chip colour — the one thing you want to see coming.
    ///   - SITES as ticks above the band: every disulphide, metal site,
    ///     ligand contact, motif, modified residue and chain break in the
    ///     chain at once, which the `sites` row can only show a window of.
    ///   - THE SELECTION as marks below it, so a selection off the end of
    ///     the window is still visible — the question "where did it go" has
    ///     an answer on screen rather than needing a scroll.
    ///   - AUTHOR NUMBERS along the bottom, so it is a ruler for the chain
    ///     as the `ruler` row is for the window.
    ///   - THE WINDOW, outlined, which is what it was always for.
    ///
    /// Still only when the panel is WINDOWED. A map of the whole chain under
    /// a panel already showing the whole chain says nothing the rows above
    /// do not, and the sites row at full width says it better.
    @ViewBuilder private var chainOverview: some View {
        if let win = window, !win.isWholeChain {
            HStack(spacing: CGFloat(IconMetrics.gridUnit)) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("whole chain")
                        .font(.system(
                            size: CGFloat(TypeScale.size(.caption))))
                        .foregroundStyle(swiftUIColour(theme.secondaryText))
                        .fixedSize()
                    Text("\(ribbon.columns.count) residues")
                        .font(.system(
                            size: CGFloat(TypeScale.size(.caption))))
                        .foregroundStyle(
                            swiftUIColour(theme.secondaryText).opacity(0.8))
                        .fixedSize()
                }
                .frame(width: CGFloat(IconMetrics.gridUnit * 10),
                       alignment: .leading)
                .help("The whole chain at once, with the part the panel is "
                      + "showing outlined on it. Helices and sheets as the "
                      + "band, gaps where the file places no coordinates, "
                      + "ticks for every site, marks for the selection. "
                      + "Click or drag to move the window.")
                Canvas { context, size in
                    Self.drawChainOverview(
                        context: context, size: size, ribbon: ribbon,
                        window: win, selected: selected, theme: theme)
                }
                // Taller than the strip it replaces (1.5) by Marc's own
                // instruction, and taller than the 3 it was first built at:
                // four bands and a row of numbers need the room, and at 3
                // the numbers were drawn below the row and clipped.
                .frame(height: CGFloat(IconMetrics.gridUnit) * 4)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            onScrub(max(0, min(1, v.location.x / mapWidth)))
                        })
                .background(GeometryReader { g in
                    Color.clear.onAppear { mapWidth = g.size.width }
                        .onChange(of: g.size.width) { _, x in mapWidth = x }
                })
            }
        }
    }

    /// The overview's drawing, static and taking everything it needs, for
    /// the same reason `drawRuler` and `drawGlyphs` are: this view's body is
    /// at the type-checker's budget and a `Canvas` closure counts toward it.
    ///
    /// Laid out in three bands of the row's height: ticks on the top fifth,
    /// the chain itself in the middle, selection marks and numbers below.
    static func drawChainOverview(context: GraphicsContext, size: CGSize,
                                  ribbon: AnnotationRibbon,
                                  window: SequenceWindow,
                                  selected: Set<Int>, theme: Theme) {
        let n = max(1, ribbon.columns.count)
        let w = size.width / CGFloat(n)
        let ink = swiftUIColour(theme.secondaryText)
        // **THE NUMBERS NEED THE BOTTOM THIRD, and the first version did
        // not give it to them.** The bands were laid out first and the
        // labels were centred on what was left, which put their baseline
        // below the row: seven residue numbers drawn and none of them
        // visible. Rendered and looked at, which is the only way that shows.
        let tickTop = size.height * 0.00, tickBottom = size.height * 0.16
        let bandTop = size.height * 0.20, bandBottom = size.height * 0.50
        let markTop = size.height * 0.54, markBottom = size.height * 0.66

        // **THE CHAIN.** Secondary structure, because at a pixel a residue
        // it is the only per-residue property with any structure left in it.
        for (i, c) in ribbon.columns.enumerated() {
            let fill: Color
            if !c.isObserved {
                fill = swiftUIColour(theme.chip)
            } else {
                switch c.secondary {
                case "H": fill = swiftUIColour(
                    Palette.colour(hue: "magenta", step: .base) ?? theme.text)
                case "E": fill = swiftUIColour(
                    Palette.colour(hue: "yellow", step: .base) ?? theme.text)
                default: fill = ink.opacity(0.45)
                }
            }
            context.fill(
                Path(CGRect(x: CGFloat(i) * w, y: bandTop,
                            width: max(w, 0.5), height: bandBottom - bandTop)),
                with: .color(fill))
        }
        // **EVERY SITE IN THE CHAIN**, which is the thing the windowed
        // `sites` row cannot show. A tick and not a glyph: at this scale a
        // letter is three residues wide and would lie about where it is.
        for (i, c) in ribbon.columns.enumerated() where c.site != nil {
            let x = CGFloat(i) * w + max(w, 1) / 2
            context.stroke(
                Path { $0.move(to: CGPoint(x: x, y: tickTop))
                       $0.addLine(to: CGPoint(x: x, y: tickBottom)) },
                with: .color(swiftUIColour(theme.text).opacity(0.75)),
                lineWidth: max(w, 1.2))
        }
        // **THE SELECTION, WHEREVER IT IS.** A selection that has scrolled
        // out of the window is otherwise invisible, and "where did it go"
        // is exactly the question a map of the chain should answer.
        for i in selected where i >= 0 && i < n {
            let x = CGFloat(i) * w
            context.fill(
                Path(CGRect(x: x, y: markTop, width: max(w, 1.5),
                            height: markBottom - markTop)),
                with: .color(swiftUIColour(theme.accent)))
        }
        // **AUTHOR NUMBERS**, at whatever interval fits, so this is a ruler
        // for the chain as the `ruler` row is for the window. Same 1-2-5
        // thinking as the ruler: the step grows until the labels stop
        // colliding rather than overprinting at a fixed interval.
        var step = 50
        while CGFloat(step) * w < 34, step < 100000 { step *= 2 }
        for (i, c) in ribbon.columns.enumerated() {
            guard let a = c.authorNumber, a % step == 0 else { continue }
            context.draw(
                Text("\(a)")
                    .font(.system(size: CGFloat(TypeScale.size(.caption)),
                                  design: .monospaced))
                    .foregroundStyle(ink),
                at: CGPoint(x: CGFloat(i) * w + w / 2,
                            y: size.height * 0.84))
        }
        // **THE WINDOW**, last so nothing draws over it. Two pixels wide at
        // minimum: on a 2000-residue chain a 150-residue window is 7% of the
        // row and a hairline outline is invisible.
        let f = window.mapFraction
        let rect = CGRect(x: f.start * size.width, y: 0.5,
                          width: max(3, f.width * size.width),
                          height: size.height - 1)
        context.stroke(Path(roundedRect: rect, cornerRadius: 2),
                       with: .color(swiftUIColour(theme.text)), lineWidth: 1.5)
    }

    /// The minimap's measured width, so a drag can be turned into a
    /// fraction of the CHAIN rather than of whatever the gesture reports.
    @State private var mapWidth: CGFloat = 1

    /// The row's tooltip, from the track's own text.
    ///
    /// A thin pass-through so the view never has to know that `confidence`
    /// needs the kind and the others do not.
    static func tooltip(for track: RibbonTrack,
                        ribbon: AnnotationRibbon) -> String {
        track.tooltip(confidence: ribbon.confidenceKind)
    }

    /// **ONE TRACK'S LABEL AND BAND, lifted out of the body.**
    ///
    /// Not a style choice: adding the `.help` for item 9 tipped this view's
    /// body over the type-checker's budget — *"unable to type-check this
    /// expression in reasonable time"*, reported against a line inside the
    /// gesture that had not changed. The third view in this file to hit
    /// that wall, and the fix is the same each time: a `@ViewBuilder`
    /// method is a separate expression however it reads to a person.
    @ViewBuilder private func trackRow(_ track: RibbonTrack) -> some View {
        HStack(spacing: CGFloat(IconMetrics.gridUnit)) {

                    // **THE ROW NAMES THE QUANTITY AND ITS GOOD END.**
                    // "confidence" over a band of colour told a reader
                    // nothing: not what the colour was, and not which way
                    // was good. B-factor and pLDDT run OPPOSITE ways — a
                    // low B is a well-ordered atom, a high pLDDT is a
                    // confident prediction — so one label for both would
                    // have inverted one of them.
                    VStack(alignment: .leading, spacing: 0) {
                        Text(track == .confidence
                             ? ribbon.confidenceKind.label
                             : track.rawValue)
                            .font(.system(
                                size: CGFloat(TypeScale.size(.caption))))
                            .foregroundStyle(swiftUIColour(theme.secondaryText))
                        // **`low = ordered` IS A TOOLTIP NOW, NOT A
                        // SUBTITLE.** Marc, 2026-11-25: *"remove 'low =
                        // ordered'"*. It is true and it is worth knowing
                        // once; a permanent second line under one row of
                        // six is a caption competing with the data it
                        // explains. It moved into the row's `.help`, which
                        // is also what item 9 asked for.
                    }
                    .frame(width: CGFloat(IconMetrics.gridUnit * 10),
                           alignment: .leading)
                    // **ITEM 9: EVERY ROW SAYS WHAT IT IS.** Six rows of
                    // coloured band with a one-word label each, and the
                    // words are the jargon — "sites", "secondary",
                    // "confidence". A reader who does not already know what
                    // a row holds has nowhere to find out.
                    .help(Self.tooltip(for: track, ribbon: ribbon))
                    // **AND THE COLOURING REACHES THE ROW THAT DRAWS IT.**
                    //
                    // `RibbonView` has held `colouring` and `figureColours`
                    // since the toggle was built, and passed NEITHER to
                    // `TrackRow`, whose own `colouring` defaults to
                    // `.chemistry`. So the segmented control set the state,
                    // the state reached this view, and the view dropped it
                    // on the floor: Chemistry and Figure Colours drew the
                    // same row, and `--seqcolour chemistry` and
                    // `--seqcolour figure` rendered byte-identical PNGs.
                    //
                    // Marc reported it on 2026-11-27 and again on
                    // 2026-11-29. The first repair was real and was one
                    // layer up: the colours used to be READ off a static
                    // `Engine.current`, which SwiftUI does not observe, and
                    // they are pushed now. They were pushed to a view that
                    // never passed them on, which is why fixing the push
                    // changed nothing a user could see.
                    //
                    // A default argument is what let this compile and keep
                    // compiling. `SequenceRowColourTests` asked whether the
                    // control existed and whether it reached
                    // `requests.sequenceColouring`, which were both true.
                    TrackRow(ribbon: ribbon, track: track, theme: theme,
                             colouring: colouring,
                             figureColours: figureColours,
                             figureScale: figureScale,
                             hovered: hovered, selected: selected,
                             outlined: outlined, window: window)
                        .contentShape(Rectangle())
                        // **MEASURED ON THE ROW, WHICH IS WHAT THE GESTURE
                        // REPORTS AGAINST.**
                        //
                        // `rowWidth` was measured on the whole panel: the
                        // `VStack` with `.padding(gridUnit)` and the leading
                        // label column inside it. A `DragGesture` reports
                        // `v.location` in the coordinate space of the view
                        // it is attached to, which is this row — narrower
                        // than the panel by the label column and the
                        // padding, 560 pt against 664 at the default window.
                        //
                        // So `column(atX:)` divided a row-local x by a panel
                        // width and every click landed short, by more the
                        // further right it was: clicking the cell for
                        // residue 10 selected 9, residue 30 selected 26,
                        // residue 70 selected 60. Marc: "ruler clicks are
                        // still displaced". It is the same class of mistake
                        // as the viewport's two rectangles, one level down.
                        .background(GeometryReader { geo in
                            Color.clear
                                .onAppear {
                                    rowWidth = geo.size.width
                                    recordForHarness(track, geo)
                                }
                                .onChange(of: geo.size.width) { _, w in
                                    rowWidth = w
                                    recordForHarness(track, geo)
                                }
                                // **AND WHEN THE WINDOW MOVES.** The panel
                                // shows a window onto the chain and settles
                                // on it after layout: 0...75 at launch and
                                // 6...69 a moment later. A harness that
                                // recorded the window once aimed its clicks
                                // with the wrong one and reported the app as
                                // displaced when it was the aim that was.
                                .onChange(of: shown) { _, _ in
                                    recordForHarness(track, geo)
                                }
                        })
                        // **HOVER, WITHOUT THE BUTTON HELD DOWN.**
                        //
                        // The rows have emitted `.hover(span)` since they
                        // were built, and the only thing that emitted it was
                        // `DragGesture.onChanged` — which does not fire
                        // until the mouse is DOWN. So a user had to drag
                        // across the sequence to get the thing hover is for,
                        // and dragging also writes a selection. Marc asked
                        // for hover twice; this is why it was never there.
                        // There is exactly one `.onHover` in the whole app,
                        // and it belongs to a rail button.
                        //
                        // The same mapping as the click, so the row cannot
                        // name one residue to the pointer and select
                        // another.
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let point):
                                guard let c = column(at: point,
                                                     width: rowWidth)
                                else { return }
                                onGesture(.hover(RibbonSpan(from: c, to: c)))
                            case .ended:
                                // A span outside the ribbon is how this
                                // gesture says "nothing", which the one
                                // consumer already reads as clearing the
                                // pointer level.
                                onGesture(.hover(RibbonSpan(from: -1, to: -1)))
                            @unknown default:
                                onGesture(.hover(RibbonSpan(from: -1, to: -1)))
                            }
                        }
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
                                    InteractionTest.lastRowClick =
                                        (v.location.x, rowWidth, c,
                                         ribbon.columns.count)
                                    InteractionTest.lastShown = shown
                                    guard let start = dragStart, start != c
                                    else {
                                        onGesture(.click(c, track))
                                        return
                                    }
                                    onGesture(.drag(RibbonSpan(
                                        from: min(start, c),
                                        to: max(start, c))))
                                }
                        )
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(IconMetrics.gridUnit / 2)) {
            if let header {
                header.frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(tracks, id: \.self) { track in
                trackRow(track)
            }
            // **UNDERNEATH THE REST**, which is Marc's own instruction and
            // is also where a summary belongs: the rows above are the
            // window, and this is the chain they are a window onto.
            chainOverview
        }
        .padding(.horizontal, Chrome.panel)
        .padding(.vertical, Chrome.inner)
        .frame(maxWidth: .infinity, alignment: .leading)
        // **GLASS, NOT AN OPAQUE GROUND.** Marc, 2026-11-27: *"Ruler box
        // panel and margin, are all supposed to be glass so the structure
        // is visible through them, it currently is not"*. It was not, and
        // this line is why: `theme.chromeGround` is opaque, so the panel
        // read as a solid box over a full-bleed canvas that was drawing the
        // structure behind it the whole time.
        //
        // `glassSurface` rather than `glassEffect` directly, because it
        // carries the snapshot branch: `ImageRenderer` loses everything
        // inside a `glassEffect`, and the sequence panel is in every stored
        // figure and every screenshot.
        .glassSurface(theme)
    }
}

/// One track, drawn column by column.
struct TrackRow: View {
    /// **ONE PLACE FOR THE THREE SECONDARY-STRUCTURE COLOURS.**
    ///
    /// The track drew them and the sequence row now can too, so they were
    /// about to be written twice — and a helix that is magenta on one row
    /// and something else on the row above it is the kind of thing nobody
    /// reports because they assume it means something.
    func secondaryColour(_ code: Character?) -> Color {
        // **THE FIGURE'S OWN THREE HUES.** See `ColourScheme.helixHue`:
        // the row drew helices magenta and loops grey while the molecule
        // drew them red and teal, and with the new button putting both
        // into this scheme at once they sat side by side disagreeing
        // about what a helix looks like.
        let hue: String
        switch code {
        case "H": hue = ColourScheme.helixHue
        case "E": hue = ColourScheme.strandHue
        default:  hue = ColourScheme.loopHue
        }
        return swiftUIColour(
            Palette.colour(hue: hue, step: .base) ?? theme.text)
    }


    /// The author-numbering ruler along the top of the sequence row.
    static func drawRuler(context: GraphicsContext, size: CGSize, w: CGFloat,
                          shown: ClosedRange<Int>,
                          ribbon: AnnotationRibbon, theme: Theme) {
        // The label interval: every 10 residues when they fit, otherwise
        // the next multiple of 10 that does. 26 pt is about the width of
        // "1234" at 9 pt plus a gap.
        var step = 10
        while CGFloat(step) * w < 26, step < 1000 { step *= 10 }
        let ink = swiftUIColour(theme.secondaryText)
        for i in shown where i >= 0 && i < ribbon.columns.count {
            let column = ribbon.columns[i]
            guard let n = column.authorNumber else { continue }
            guard n % step == 0 else {
                // A tick at every fifth, with no label, so the eye can count
                // between the numbers.
                if n % max(step / 2, 1) == 0, w >= 4 {
                    let x = SequenceRowGeometry.centreX(
                        ofColumn: i, shown: shown, width: size.width)
                    context.stroke(
                        Path { $0.move(to: CGPoint(x: x, y: size.height - 3))
                               $0.addLine(to: CGPoint(x: x, y: size.height)) },
                        with: .color(ink.opacity(0.6)), lineWidth: 0.5)
                }
                continue
            }
            // Window-relative, like the glyphs and the hit test. See the
            // note on the colour band: this line is why clicking residue 50
            // selected residue 81.
            let x = SequenceRowGeometry.centreX(ofColumn: i, shown: shown,
                                           width: size.width)
            context.draw(
                Text("\(n)")
                    .font(.system(size: CGFloat(TypeScale.size(.caption)),
                                  design: .monospaced))
                    .foregroundStyle(ink),
                at: CGPoint(x: x, y: size.height / 2))
        }
    }

    /// The letters and numbers, drawn over the colour band.
    ///
    /// Static and taking everything it needs, so the `Canvas` closure stays
    /// small — this view's body is already the kind of expression the
    /// type-checker gives up on.
    static func drawGlyphs(context: GraphicsContext, size: CGSize, w: CGFloat,
                           shown: ClosedRange<Int>,
                           ribbon: AnnotationRibbon, track: RibbonTrack,
                           theme: Theme,
                           cellRGBFor: (RibbonColumn) -> (Float, Float, Float)
                             = { c in
                                 let k = ResidueColouring.colour(
                                     ResidueColouring.chemistry(
                                         ofOneLetter: c.oneLetter))
                                 return (k.r, k.g, k.b)
                             }) {
        let size9 = CGFloat(TypeScale.size(.caption))
        for i in shown where i >= 0 && i < ribbon.columns.count {
            let column = ribbon.columns[i]
            // **RELATIVE TO THE WINDOW'S FIRST COLUMN.** Using the
            // absolute index would draw a windowed panel off the right of
            // its own row, which is the obvious way to get this wrong.
            let x = SequenceRowGeometry.centreX(ofColumn: i, shown: shown,
                                           width: size.width)
            let cellRGB = cellRGBFor(column)
            switch track {
            case .sequence:
                // **BLACK OR WHITE BY THE CELL'S OWN LIGHTNESS.**
                //
                // This was the theme's text colour, which was right only
                // while the cell was painted from the theme. The cells now
                // carry residue chemistry — orange, teal, blue, red, violet
                // — and a fixed white ink is unreadable on the light end of
                // that. OKLab lightness rather than a channel average,
                // because `Colour.lightness` is what the rest of the project
                // already uses to make this decision.
                // **THE CELL THAT WAS ACTUALLY PAINTED**, not the
                // chemistry colour: with the row mirroring the figure the
                // two differ, and a fixed ink would be unreadable on half
                // the palette.
                let L = OKLab.lightness(sRGB: cellRGB)
                let ink: Color = L > 0.62 ? .black : .white
                var text = Text(String(column.oneLetter))
                    .font(.system(size: size9, design: .monospaced))
                    .foregroundStyle(ink)
                // A residue in SEQRES with no coordinates is not a residue
                // you can measure. Dimmed rather than hidden, because it IS
                // part of the construct and a reader counting residues needs
                // to see it.
                if !column.isObserved {
                    text = text.foregroundStyle(ink.opacity(0.45))
                }
                context.draw(text, at: CGPoint(x: x, y: size.height / 2))
            case .sites:
                // **SHAPE, NOT HUE.** S disulphide · M metal · L ligand ·
                // * motif · + modified · / gap. A reader with red–green
                // CVD loses nothing, which is the rule the selection
                // highlight and the secondary row already follow.
                guard let g = column.site else { continue }
                context.draw(
                    Text(String(g))
                        .font(.system(size: size9, weight: .semibold,
                                      design: .monospaced))
                        .foregroundStyle(swiftUIColour(theme.text)),
                    at: CGPoint(x: x, y: size.height / 2))
            case .secondary:
                // H and E as themselves; coil draws nothing, which is what
                // a wiring diagram does.
                guard let ss = column.secondary, ss != "C", ss != "-" else {
                    continue
                }
                context.draw(
                    Text(String(ss))
                        .font(.system(size: size9, weight: .semibold,
                                      design: .monospaced))
                        .foregroundStyle(swiftUIColour(theme.text)),
                    at: CGPoint(x: x, y: size.height / 2))
            default:
                continue
            }
        }
    }

    let ribbon: AnnotationRibbon
    let track: RibbonTrack
    let theme: Theme
    var colouring: SequenceColouring = .chemistry
    var figureColours: [UInt8]?
    /// The ramp those indices point into. See the lookup in this view.
    var figureScale: Ramp?
    /// The span under the pointer, drawn over the track.
    var hovered: RibbonSpan?
    /// What the script says is selected, which may have come from the 3D
    /// view rather than from this ribbon.
    var selected: Set<Int> = []
    var outlined: Set<Int> = []
    var window: SequenceWindow?

    /// The columns this row draws. Everything in the row's geometry is in
    /// terms of these, so a windowed panel and a whole one share one path
    /// rather than two that can disagree.
    private var shown: ClosedRange<Int> {
        window.map { $0.range } ?? 0...max(0, ribbon.columns.count - 1)
    }

    var body: some View {
        Canvas { context, size in
            guard !ribbon.columns.isEmpty else { return }
            // **THE WINDOW'S WIDTH, NOT THE CHAIN'S.** Dividing by the
            // whole chain would keep the cells at their unreadable size
            // and draw only the window's share of the row, which looks
            // exactly like a panel that has lost most of its data.
            let w = SequenceRowGeometry.cellWidth(shown: shown, width: size.width)
            // **RELATIVE TO THE WINDOW'S FIRST COLUMN, AND ONLY THE
            // WINDOW'S COLUMNS.**
            //
            // This was `ribbon.columns.enumerated()` at `CGFloat(i) * w`:
            // every column in the chain, drawn at its ABSOLUTE position,
            // while `drawGlyphs` drew window-relative and `column(at:)` hit
            // tested window-relative. Marc found it from the outside —
            // *"in the ruler i clicked on residue 50 and residue 81 is
            // selected"* — and the arithmetic says it exactly: the window
            // began at column 31, so the band and the ruler put residue 50
            // where the hit test reads 31 + 50.
            //
            // Three drawing paths and one hit test over one geometry, and
            // the one with the comment explaining the correction was the
            // one that had it. `shown` is now the loop, so a column outside
            // the window cannot be drawn at all.
            for i in shown where i >= 0 && i < ribbon.columns.count {
                let rect = CGRect(
                    x: SequenceRowGeometry.leadingX(ofColumn: i, shown: shown,
                                               width: size.width),
                    y: 0, width: max(w, 0.5), height: size.height)
                context.fill(Path(rect),
                             with: .color(colour(for: ribbon.columns[i])))
            }
            // **THE SEQUENCE, AS LETTERS.** Marc: "these panels need
            // fleshing out with more annotation and actual sequences with
            // numbering."
            //
            // `RibbonColumn` has carried `oneLetter`, `authorNumber`,
            // `secondary` and `isObserved` since it was written. The view
            // drew a coloured rectangle per residue and none of it — a row
            // labelled "sequence" that showed no sequence, which is the
            // defect this project keeps finding, in the one place a reader
            // looks to check a figure.
            //
            // Drawn only when a cell is wide enough to hold a glyph, so a
            // 2000-residue chain degrades to the colour band it was rather
            // than to a smear of overlapping letters. 6 pt is where SF Mono
            // at 9 pt stops colliding.
            if w >= 6 {
                Self.drawGlyphs(context: context, size: size, w: w,
                                shown: shown,
                                ribbon: ribbon, track: track, theme: theme,
                                cellRGBFor: { c in
                                    let k = colour(for: c)
                                    let n = NSColor(k)
                                        .usingColorSpace(.sRGB)
                                    return (Float(n?.redComponent ?? 0),
                                            Float(n?.greenComponent ?? 0),
                                            Float(n?.blueComponent ?? 0))
                                })
            }
            // **AUTHOR NUMBERING, ON THE SEQUENCE ROW.**
            //
            // The author number is the frame §9.1 makes load-bearing: it is
            // what a paper cites and what `residue 170 of chain E` means.
            // Sequential position is not, and a panel that showed one while
            // the grammar used the other would be a trap.
            //
            // Every tenth labelled, every fifth ticked, and only when there
            // is room — the labels are drawn at whatever interval keeps them
            // from colliding, so zooming out thins them rather than
            // overprinting.
            if track == .ruler {
                Self.drawRuler(context: context, size: size, w: w,
                               shown: shown,
                               ribbon: ribbon, theme: theme)
            }
            // THE HOVER, drawn as an outline rather than a fill.
            //
            // A filled highlight would hide the very track it is pointing
            // at — the residue's own secondary structure or observed state
            // is what the user is hovering to read.
            // THE SELECTION, WHEREVER IT CAME FROM.
            //
            // `ANNOTATION.md` §9 asks for a ribbon "linked bidirectionally to
            // the 3D view", and only one direction existed: the ribbon wrote
            // `select` lines that nothing read back, so clicking a residue in
            // the viewport left the ribbon blank. A link that runs one way is
            // the half that is easy to build and useless on its own — you can
            // select a region and then have to find it by eye.
            //
            // Drawn UNDER the hover outline and in the accent, so the two
            // never read as one thing: one is where the pointer is, the other
            // is what the script says.
            // Each selected column drawn as itself. Adjacent ones abut
            // and read as one band, which is what a range should look
            // like; a disulphide reads as two marks, which is what it is.
            if !selected.isEmpty {
                let fill = swiftUIColour(theme.accent).opacity(0.35)
                for c in selected where shown.contains(c) {
                    context.fill(
                        Path(CGRect(x: CGFloat(c - shown.lowerBound) * w,
                                    y: 0.5,
                                    width: max(w, 1),
                                    height: size.height - 1)),
                        with: .color(fill))
                }
            }
            // **SEARCH MATCHES ARE OUTLINED, NOT FILLED.** Fable: "matches
            // are outlined and Return selects them". A fill would be
            // indistinguishable from the selection drawn just above, and
            // the whole point is that a search has not selected anything
            // yet. Drawn in the text colour, dashed, so it reads as a
            // marker rather than as state.
            if !outlined.isEmpty {
                let ink = swiftUIColour(theme.text)
                let style = StrokeStyle(lineWidth: 1.5, dash: [3, 2])
                // **ONE BOX PER RUN, NOT PER CELL.** A six-residue motif
                // at a column width of five points drew six adjacent
                // dashed boxes, which merged into a solid white block —
                // less legible than no outline at all, and it hid the
                // residues it was pointing at. A run is one match and
                // reads as one box at any zoom.
                for run in SequenceSearch.runs(of: outlined)
                where run.overlaps(shown) {
                    let x = CGFloat(run.lowerBound - shown.lowerBound) * w
                    let width = CGFloat(run.count) * w
                    context.stroke(
                        Path(CGRect(x: x, y: 1, width: max(width, 1),
                                    height: size.height - 2)),
                        with: .color(ink), style: style)
                }
            }
            if let hovered, hovered.to >= hovered.from,
               hovered.to >= shown.lowerBound, hovered.from <= shown.upperBound {
                // **WINDOW-RELATIVE, LIKE EVERY OTHER MARK ON THIS ROW.**
                //
                // This was `CGFloat(hovered.from) * w` — an ABSOLUTE column
                // index times the window's cell width — while the selection
                // fill two blocks up uses `c - shown.lowerBound` and the
                // search outline uses `run.lowerBound - shown.lowerBound`.
                // Three marks on one row, two of them window-relative and
                // one not, so on any zoomed panel the box you are dragging
                // sat `shown.lowerBound` cells to the RIGHT of the cells it
                // was actually selecting. Marc: *"clicking on a residue in
                // the ruler is still off register"* — the click was landing
                // on the right column and the box was drawn in the wrong
                // place, which is indistinguishable from outside.
                //
                // Found by fable's end-to-end review, 2026-11-29. Clamped to
                // the window as well, so a span that starts before the first
                // visible column draws from the edge rather than off it.
                let from = max(hovered.from, shown.lowerBound)
                let to = min(hovered.to, shown.upperBound)
                let x = SequenceRowGeometry.leadingX(
                    ofColumn: from, shown: shown, width: size.width)
                let width = CGFloat(to - from + 1) * w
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
    /// **THE FIGURE'S OWN COLOUR FOR ONE RESIDUE**, or nil where it has
    /// none — a residue outside the model, or no figure colours pushed yet.
    ///
    /// Extracted because two modes now ask the same question: `.figure`
    /// ("mirror the figure") and `.bfactor` ("show me this one quantity,
    /// and the figure is already showing it"). Two copies of a palette
    /// lookup is how the row and the figure come to disagree about the
    /// same indices, which is the defect this whole path exists to avoid.
    ///
    /// **THE FIGURE'S OWN SCALE, NOT THE DEFAULT ONE.** These indices come
    /// from the figure, and a continuous scheme emits slots in a 64-entry
    /// block holding its ramp. A no-argument lookup would read viridis out
    /// of a charge figure and look like a fourth opinion about the same
    /// colours.
    private func figureColour(for column: RibbonColumn) -> Color? {
        guard let r = column.residueIndex,
              let indices = figureColours, r >= 0, r < indices.count
        else { return nil }
        let table = PaletteTexture.indices(scale: figureScale)
        let i = Int(indices[r])
        guard i >= 0, i < table.count else { return nil }
        return swiftUIColour(table[i])
    }

    private func colour(for column: RibbonColumn) -> Color {
        // **THE RULER IS AN AXIS, NOT DATA.** It took the sequence row's
        // fill when it was added, so the numbers were grey on the same
        // saturated blue as the residues and could barely be read. A ruler
        // that competes with the rows it measures is worse than none.
        if track == .ruler { return .clear }
        // The sites row is sparse by nature — most residues carry no
        // marker — so an unmarked cell is empty rather than a block of
        // colour that would read as data.
        if track == .sites {
            return column.site == nil ? .clear : swiftUIColour(theme.chip)
        }
        guard column.isObserved else {
            return swiftUIColour(theme.chip)
        }
        switch track {
        case .sequence:
            // **THE FIGURE'S OWN COLOUR, WHEN ASKED FOR.** The row then
            // doubles as a legend — PyMOL's behaviour, and what Fable's
            // design asks for. Falls back to chemistry where the figure has
            // no colour for a residue, rather than drawing a gap.
            if colouring == .figure, let c = figureColour(for: column) {
                return c
            }
            // **OR BY B-FACTOR**, Marc's 2026-12-11 button, and the only
            // one of the row's modes whose quantity is CONTINUOUS.
            //
            // The figure's own colours first, for the reason every other
            // mode here gives: the renderer decides what colour a residue
            // is and a panel that worked it out again would disagree with
            // the picture it sits under. `figureResidueColours` hands them
            // over only while the script is in the B-factor scheme, which
            // is what the button itself writes, so this is the normal path
            // and not the exception.
            //
            // **THE FALLBACK IS THE PANEL'S OWN SCALE, DELIBERATELY.**
            // Reached only when the figure is in some other scheme, where
            // there is no figure B-factor colour to agree with. It is then
            // the same expression, the same ramp and the same fixed 0–100
            // clamp as the confidence track directly below — so the two
            // B-factor bands in one window read against one scale, rather
            // than the row auto-scaling and the track not. `confidenceKind`
            // carries the pLDDT case, which runs the other way and has its
            // own ramp: a predicted model's row must not invert.
            if colouring == .bfactor {
                if let c = figureColour(for: column) { return c }
                guard let b = column.confidence else {
                    return swiftUIColour(theme.chip)
                }
                return swiftUIColour(
                    ribbon.confidenceKind.ramp.colour(for: max(0, min(100, b))))
            }
            // **OR BY SECONDARY STRUCTURE**, which Marc asked for as a
            // third button. The sequence row then carries the same three
            // classes the track below it does and the same ones the
            // figure is put into, so all three agree.
            if colouring == .secondary {
                return secondaryColour(column.secondary)
            }
            // **OR BY MOTIF**, Marc's fourth button, 2026-12-04. The
            // colour comes from `ColourScheme.motifColours` — the one
            // table the figure and the legend read — so the row cannot
            // disagree with the molecule about what colour the DFG is.
            //
            // A residue in no motif keeps the default grey, exactly as
            // it does on the figure: most of a kinase is outside the
            // KLIFS pocket, and colouring the rest would claim a
            // membership the database did not assert.
            if colouring == .motif {
                guard let c = column.motifColour else {
                    return swiftUIColour(theme.secondaryText)
                }
                return swiftUIColour(c)
            }
            // **OR BY DOMAIN**, Marc's 2026-12-11 button, by the same
            // rule and from the same kind of table: the colour comes from
            // `ColourScheme.domainColours`, which the figure and the
            // legend also read, so the row cannot disagree with the
            // molecule about where the kinase domain ends.
            //
            // A residue in no domain keeps the default grey, exactly as
            // it does on the figure. That is not a gap in the data: the
            // linkers and tails BETWEEN Pfam domains are real and Pfam is
            // correct to say nothing about them, and colouring them would
            // claim a membership InterPro did not assert.
            if colouring == .domain {
                guard let c = column.domainColour else {
                    return swiftUIColour(theme.secondaryText)
                }
                return swiftUIColour(c)
            }
            // **BY CHEMISTRY**, using the grammar's own classes so the panel
            // and `show the hydrophobic residues as sticks` cannot disagree.
            // See `ResidueColouring` for why this is not BLOSUM.
            return swiftUIColour(ResidueColouring.colour(
                ResidueColouring.chemistry(ofOneLetter: column.oneLetter)))
        case .secondary:
            return secondaryColour(column.secondary)
        // LAYER ④, drawn where the user asserted something and left as the
        // ground everywhere else. A lane that filled the whole width in the
        // accent would claim the entire chain had been annotated, which is
        // the opposite of what an assertion is for.
        case .asserted:
            return column.assertedAs == nil
                ? swiftUIColour(theme.chip)
                : swiftUIColour(theme.accent)
        case .confidence:
            // **A HEAT BAND, NOT A BOOLEAN — AND NOT ALWAYS THE SAME BAND.**
            //
            // Low B-factor is ordered and reads cool; high is mobile and
            // reads warm — the convention every crystallographer already
            // has in their head from `colour by B-factor`. A residue with
            // no coordinates draws the chip colour, which is the gap the
            // sequence row's dimmed letter also marks.
            //
            // **pLDDT RUNS THE OTHER WAY, SO IT GETS THE OTHER RAMP.**
            // This row read `Ramps.bFactor` whatever the quantity was,
            // while the row's own label and its tooltip already switched
            // on `confidenceKind`. So a predicted model drew a figure in
            // deep blue — pLDDT above 90, the confident end — above a band
            // in yellow, which on the B-factor ramp is the mobile end: the
            // same number, read two opposite ways, in one window.
            // `AnnotationRibbon` states the hazard in its own first
            // paragraph — *"one label for both would invert one of them"* —
            // and inverting is exactly what the COLOUR went on doing after
            // the label was fixed. Found by looking at the App Store
            // capture `06-predicted` on 2026-12-10, not by a test.
            //
            // The scale is fixed at 0–100 rather than normalised to the
            // structure's own range, because a band that rescales itself
            // makes a well-ordered structure look as mobile as a bad one.
            // Both quantities are 0–100 by definition, so one clamp serves.
            guard let b = column.confidence else {
                return swiftUIColour(theme.chip)
            }
            return swiftUIColour(
                ribbon.confidenceKind.ramp.colour(for: max(0, min(100, b))))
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

/// LABELS, DRAWN WHERE THE RESIDUES ARE.
///
/// `label residues 42 to 45 with their names` produced labels in a PDF export
/// — "4 of 4 residues named · all labels legible" — and **nothing in the live
/// viewport**. So the one surface where a user judges whether a label sits in
/// the right place was the one surface that did not show it, and the only way
/// to find out was to export the file and open it.
///
/// SwiftUI TEXT OVER THE METAL CANVAS, not glyphs in the scene. Text drawn
/// into the 3D scene has to be rasterised at some size and then scales with
/// the camera; chrome stays crisp, picks up the system's font rendering, and
/// — the reason that matters here — **cannot reach an export**, so a label
/// positioned by this can never be mistaken for the figure's own typography.
/// The PDF exporter remains the one thing that puts a label in a figure.
///
/// `TimelineView(.animation)` re-projects every frame because the camera is
/// driven by the display link rather than by SwiftUI state: without it the
/// labels would stay where the residues *were* when the script last changed,
/// which is worse than no labels — they would name the wrong things while you
/// rotated.
extension CanvasWorkspace {
    /// Points per ångström at the camera's target plane.
    ///
    /// The orthographic projection's half-height is `distance · tan(fov/2)`
    /// — the same expression `Camera.unjitteredProjection` uses — so the
    /// viewport covers twice that in world units, and the ratio is exact
    /// rather than calibrated. The app's camera is orthographic, which is
    /// what makes "exact" available at all: under perspective a scale bar is
    /// only true at one depth, and a bar that is true at one depth is a bar
    /// a reader will misuse at every other.
    /// How much the snapshot's figure was shrunk to fit the canvas.
    ///
    /// 1 in every normal run: there is no bitmap, the Metal view draws at
    /// the canvas's own size, and nothing is scaled.
    static func snapshotFit(canvas: CGSize) -> Double {
        guard let shot = GAWPApp.snapshotFigure else { return 1 }
        // The figure is rendered at scale 2, so its size in POINTS is half
        // its pixels — the same factor `storeFigure` applies when it asks
        // for `Int(size.width) * 2`.
        let fw = Double(shot.width) / 2, fh = Double(shot.height) / 2
        guard fw > 0, fh > 0, canvas.width > 0, canvas.height > 0 else {
            return 1
        }
        return min(Double(canvas.width) / fw, Double(canvas.height) / fh)
    }

    static func pointsPerAngstrom(_ camera: Camera, height: CGFloat) -> Double {
        let halfHeight = Double(camera.distance)
            * tan(Double(camera.fieldOfView) * .pi / 360)
        guard halfHeight > 0, height > 0 else { return 0 }
        return Double(height) / (2 * halfHeight)
    }
}

struct ViewportLabelOverlay: View {
    let structure: Structure
    let residues: [Int]
    let camera: () -> Camera
    let theme: Theme

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { _ in
                let aspect = Float(geo.size.width
                                   / max(geo.size.height, 1))
                let placed = ViewportLabels.place(
                    residues: residues, in: structure,
                    camera: camera(), aspect: aspect)
                ForEach(placed, id: \.residue) { p in
                    Text(p.text)
                        .font(.system(
                            size: CGFloat(TypeScale.size(.caption)),
                            weight: .medium, design: .monospaced))
                        .foregroundStyle(swiftUIColour(theme.text))
                        .padding(.horizontal,
                                 CGFloat(IconMetrics.gridUnit / 2))
                        .padding(.vertical,
                                 CGFloat(IconMetrics.gridUnit / 4))
                        .background(
                            RoundedRectangle(
                                cornerRadius:
                                    CGFloat(IconMetrics.gridUnit / 4))
                                .fill(swiftUIColour(theme.chromeGround)
                                        .opacity(0.85)))
                        .position(x: geo.size.width * p.x,
                                  y: geo.size.height * p.y)
                }
            }
        }
        // The labels name things; they must never swallow a click meant for
        // the molecule underneath them.
        .allowsHitTesting(false)
    }
}

/// **The Ramachandran plot, over the figure.**
///
/// Marc, 2026-11-23: "add the ramachandran ... as an overlay on the
/// workspace, make the data points interactive with the protein selection in
/// the viewer."
///
/// AN OVERLAY RATHER THAN A FIFTH WORKSPACE. `INTERFACE.md` §1 gives ⌘1–4
/// and four workspaces; adding a fifth would be an interface change, and the
/// plot is something you look at BESIDE the molecule rather than instead of
/// it — which is also what makes the two-way interaction worth having.
///
/// It decides nothing: `RamachandranPlot` places the points, finds the one
/// under a click and writes the statement, so every rule here is reachable
/// by a test. This view draws and reports.
struct RamachandranOverlay: View {
    let structure: Structure
    let placed: [RamachandranPlot.Placed]
    /// Residue indices currently selected in the viewer, drawn filled.
    let selected: Set<Int>
    let theme: Theme
    /// §1: a click WRITES A LINE. It does not reach into the scene.
    let onStatement: (String) -> Void

    // **THE SAME PLOT IN TWO PLACES, NOT TWO PLOTS.**
    //
    // Marc's second margin tab is a Ramachandran plot, and this view
    // already is one. A second implementation for the panel would be a
    // rule written twice: the region boundaries, the outlier colouring,
    // the hit radius and the statement a click writes would all exist in
    // two files, and the next correction would reach one of them.
    //
    // So the CHROME is what differs. An overlay needs a heading and an
    // opaque ground because it floats over the figure; inside the margin
    // panel, the heading is the panel's and the ground is its glass, and
    // drawing a second heading under the first is how a column starts
    // looking like a list of boxes.

    /// Drawn with its own heading and ground, as an overlay. False inside
    /// the margin panel, which supplies both.
    var chrome: Bool = true
    /// How many models the file holds. An NMR ensemble puts a point per
    /// residue PER MODEL on the plot, and the caption has to say so.
    var models: Int = 1
    /// Overrides the square's side. The margin panel is 304 pt wide and
    /// the plot has to fit what is left after its padding.
    var sideOverride: CGFloat? = nil

    /// **HOW TALL THE CAPTION TURNED OUT TO BE**, reported to whoever is
    /// sizing the square. Marc, 2026-12-10: *"Resize the ramachandran plot
    /// to fill and fit its panel"*.
    ///
    /// The caller has to compute the square — it is the only one holding a
    /// bounded height — but it cannot know how many lines the caption will
    /// wrap to, and every attempt to guess was wrong somewhere. A fraction
    /// of the panel height left a band of empty glass in a tall panel; a
    /// fixed reserve starved the plot to its 80 pt floor in a short one,
    /// which is what it was doing when this was looked at in the real
    /// window. Letting the plot fill the space instead was worse again:
    /// the geometry there is proposed unbounded, so the square came out
    /// 355 pt in a 125 pt slot and was clipped at two edges.
    ///
    /// So the view that draws the caption measures it, and the view that
    /// has the height does the arithmetic. Neither guesses.
    var onCaptionHeight: (CGFloat) -> Void = { _ in }

    /// **HOW MUCH COLUMN IS LEFT UNDER THE PLOT AND ITS CAPTION.**
    ///
    /// Zero for the floating overlay, where there is none. The panel
    /// computes it from the same geometry it computes the square from, so
    /// the two cannot disagree about how much room there is. See
    /// `outliers` for what fills it and why the plot cannot.
    var spare: CGFloat = 0

    /// Needed to turn an outlier into a name and a sentence. Nil keeps the
    /// list away rather than printing residue indices, which are an
    /// implementation detail no reader has ever been shown.
    var outlierStructure: Structure? = nil

    /// The plot is square and sized so it reads at a glance without taking
    /// the figure's space. §2's grid unit keeps it on the same rhythm as
    /// every other panel.
    /// **THE AXIS GUTTER**, in points: the ψ scale up the left and the φ
    /// scale under the bottom.
    ///
    /// A Ramachandran plot with no numbers on it is a scatter of dots in a
    /// box. The 0° cross was the only orientation a reader was given, and
    /// which way is +180 is exactly what a reader coming to the panel does
    /// not know. The square loses these points rather than the labels
    /// being drawn inside it: the top-left quadrant is where the α points
    /// are, and that is the corner a label would land in.
    static let axisGutter: CGFloat = 26

    private var side: CGFloat {
        max(60, (sideOverride ?? CGFloat(IconMetrics.gridUnit) * 26)
              - Self.axisGutter)
    }
    private var hitRadius: Double { 0.035 }

    var body: some View {
        if chrome {
            VStack(alignment: .leading,
                   spacing: CGFloat(IconMetrics.gridUnit) / 2) {
                Text("Ramachandran")
                    .font(.system(size: CGFloat(TypeScale.size(.caption)),
                                  weight: .semibold))
                    .foregroundStyle(swiftUIColour(theme.text))
                inner
            }
            .padding(CGFloat(IconMetrics.gridUnit))
            .background(swiftUIColour(theme.chromeGround).opacity(0.92))
            .clipShape(RoundedRectangle(
                cornerRadius: CGFloat(IconMetrics.gridUnit) / 2))
        } else {
            inner
        }
    }

    /// The plot and its caption, which both callers want.
    /// **THE PLOT WITH NUMBERS ON IT.**
    ///
    /// ψ up the left, φ along the bottom, −180 / 0 / 180 on each. The
    /// labels sit OUTSIDE the square, in `axisGutter`, because the inside
    /// of a Ramachandran plot is not empty where a label would go: the
    /// top-left quadrant holds the α points, which in 1ATP is the densest
    /// region on the plot.
    private var axedPlot: some View {
        let tick = CGFloat(TypeScale.size(.caption)) - 2
        let ink = swiftUIColour(theme.secondaryText)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 4) {
                // The ψ scale, top to bottom, which is +180 down to −180
                // because the plot's own y runs the reader's way up.
                VStack(alignment: .trailing, spacing: 0) {
                    Text("180").font(.system(size: tick)).foregroundStyle(ink)
                    Spacer(minLength: 0)
                    Text("ψ").font(.system(size: tick, weight: .semibold))
                        .foregroundStyle(ink)
                    Spacer(minLength: 0)
                    Text("−180").font(.system(size: tick))
                        .foregroundStyle(ink)
                }
                .frame(width: Self.axisGutter - 4, height: side)
                plot
            }
            HStack(spacing: 0) {
                Spacer(minLength: 0).frame(width: Self.axisGutter)
                Text("−180").font(.system(size: tick)).foregroundStyle(ink)
                Spacer(minLength: 0)
                Text("φ").font(.system(size: tick, weight: .semibold))
                    .foregroundStyle(ink)
                Spacer(minLength: 0)
                Text("180").font(.system(size: tick)).foregroundStyle(ink)
            }
            .frame(width: Self.axisGutter + side)
        }
    }

    /// **THE OUTLIERS, NAMED AND CLICKABLE — AND WHY THEY ARE HERE.**
    ///
    /// Marc, twice: *"Resize the ramachandran plot to fill and fit its
    /// panel"* (2026-12-10) and *"Ramachandran plot still not filling the
    /// panel"* (2026-12-11). Measured in the real window on 2026-12-12
    /// with `--tab rama --expand`: the expanded panel is about 1140 px of
    /// column and the plot with its caption uses about 535 of them. The
    /// rest is black.
    ///
    /// **AND THE PLOT CANNOT TAKE IT.** φ and ψ both run −180 to 180, so
    /// the plot is square by construction; the column is 304 pt wide and
    /// far taller than that, so the square is WIDTH-limited and is already
    /// as large as it can be. Stretching it would be a lie about the
    /// axes — a Ramachandran plot with a different scale on each axis is
    /// not one.
    ///
    /// So the space is filled with the thing a reader opens this panel
    /// for. The caption has always said "4 outliers" and never which
    /// four, and finding them meant hunting four dots among 352. Each row
    /// writes the same sentence a click on its dot writes, through the
    /// same `onStatement` — which the margin turns into a select AND a
    /// look at — so the list and the plot cannot disagree about what a
    /// point is.
    ///
    /// Only in the panel, and only when there is room: as an overlay
    /// floating over the figure there is none, and a list that pushed the
    /// plot off its own glass would be worse than the black.
    @ViewBuilder
    private var outliers: some View {
        let bad = placed.filter { $0.region == .outlier }
        // **AND THEN THE ALLOWED ONES, WHICH IS WHAT FILLS IT.**
        //
        // Four outliers is four rows, and on a well-refined structure it
        // is none — so a list of outliers alone leaves most of the panel
        // black on exactly the files that look best. The allowed band is
        // the one a reviewer reads next: 1ATP is 352 residues, 294
        // favoured and 4 outliers, so 54 are allowed-but-not-favoured,
        // and that is more than the column can show. The space decides
        // how many, which means this panel is full on any structure that
        // has something to say and short only when there is nothing.
        let ok = placed.filter { $0.region == .allowed }
        if spare > 40, !(bad.isEmpty && ok.isEmpty),
           let s = outlierStructure {
            // **AS MANY AS FIT, AND THE COUNT OF THE REST.** A list that
            // runs past the panel is the scrollbar the plot was moved out
            // of in the first place.
            // **THE COUNT IS IN THE HEADING, NOT IN A LAST LINE.**
            //
            // It was `and 48 more` at the foot of the list, which is the
            // one row a clip takes first — so the list had to be sized
            // conservatively to protect it, and the panel came back with
            // 75 pt of black under ten rows. Measured in the real window
            // on 2026-12-12. With the total in the heading the list can
            // fill the space it has: over-filling now costs one residue
            // off the bottom and nothing a reader needs, and the only
            // honest alternative — measuring a row and reporting it back,
            // as the caption does — is a second geometry round trip for
            // a line of text whose height is a type size.
            //
            // **THE ROW IS MEASURED, NOT ESTIMATED — like the caption
            // above it, and for the same reason.**
            //
            // It was `caption + 4`, which left three rows of black; then
            // `caption + 2`, which drew half a row into the clip. Both
            // were guesses at a height SwiftUI already knows, and the
            // comment over `onCaptionHeight` says what happens to guesses
            // here: *"every attempt to guess was wrong somewhere"*. So the
            // first row reports what it actually came out as, and the
            // arithmetic uses that. It converges in one pass because a
            // row's height does not depend on how many rows there are.
            let rowHeight = max(8, measuredRow)
            let headings: CGFloat = (bad.isEmpty ? 0 : rowHeight)
                + (ok.isEmpty ? 0 : rowHeight)
            // **NO SAFETY ROW, BECAUSE THE ROW IS MEASURED.** While the
            // height was a guess this took one row off the end, since
            // filling to the last point left a HALF-DRAWN row at the clip
            // — which reads as a bug rather than as a list that is longer
            // than the panel. With the real pitch the division is exact
            // and the margin is waste.
            let room = max(1, Int((spare - headings) / rowHeight))
            let badShown = Array(bad.prefix(room))
            let okShown = Array(ok.prefix(max(0, room - badShown.count)))
            VStack(alignment: .leading, spacing: 1) {
                if !badShown.isEmpty {
                    listHeading("outliers · \(bad.count)")
                    ForEach(Array(badShown.enumerated()), id: \.offset) {
                        _, p in outlierRow(p, in: s)
                    }
                }
                if !okShown.isEmpty {
                    listHeading("allowed, not favoured · \(ok.count)")
                    ForEach(Array(okShown.enumerated()), id: \.offset) {
                        _, p in outlierRow(p, in: s)
                    }
                }
            }
        }
    }

    private func listHeading(_ text: String) -> some View {
        Text(text)
            .font(.system(size: CGFloat(TypeScale.size(.caption)),
                          weight: .semibold))
            .foregroundStyle(swiftUIColour(theme.secondaryText))
    }

    /// What one row of the list actually came out as, in points, reported
    /// by the first row that drew. See `rowHeight` in `outliers`.
    @State private var measuredRow: CGFloat = 15

    private func outlierRow(_ p: RamachandranPlot.Placed,
                            in s: Structure) -> some View {
        let name: String = {
            guard p.residueIndex >= 0, p.residueIndex < s.residues.count
            else { return "residue" }
            let r = s.residues[p.residueIndex]
            let chain = s.chains[Int(r.chainIndex)].authAsymID
            return r.label(chainID: chain)
        }()
        return Button {
            if let line = RamachandranPlot.statement(for: p, in: s) {
                onStatement(line)
            }
        } label: {
            HStack(spacing: 6) {
                Text(name)
                    .font(.system(size: CGFloat(TypeScale.size(.caption)),
                                  design: .monospaced))
                    .foregroundStyle(swiftUIColour(theme.text))
                Text("φ \(Int(p.phi.rounded()))° ψ \(Int(p.psi.rounded()))°")
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            // **THE ROW REPORTS ITS OWN HEIGHT.** One point of the VStack's
            // spacing goes with it, because what `room` divides by is the
            // pitch from one row to the next rather than the height of a
            // line of text.
            .background(GeometryReader { r in
                Color.clear
                    .onAppear { measuredRow = r.size.height + 1 }
                    .onChange(of: r.size.height) { _, h in
                        measuredRow = h + 1
                    }
            })
        }
        .buttonStyle(.plain)
    }

    /// **THE PLOT'S OWN EVIDENCE THAT IT RAN**, as the lasso path has.
    /// `show the ramachandran` parses, the scene records it, the view is
    /// composed on that flag — and a window opened on a script containing
    /// it showed no plot. Nothing could say which of those was false,
    /// because the view reported nothing.
    ///
    /// **ON `inner`, WHICH BOTH BRANCHES DRAW.** It was first attached to
    /// the chrome title, and the margin panel passes `chrome: false` — so
    /// the readout measured the canvas copy only and reported zero for
    /// the panel. A check that reads one of two paths is the defect this
    /// whole thread is about, and it had reappeared inside the check.
    private var reported: some View {
        Color.clear.onAppear {
            InteractionTest.ramaPointsDrawn = placed.count
        }
    }

    private var inner: some View {
        VStack(alignment: .leading,
               spacing: CGFloat(IconMetrics.gridUnit) / 2) {
            axedPlot
                .background(reported)
                .background(GeometryReader { g in
                    // **WHERE IT LANDED, not just that it ran.** The
                    // count alone said 74 points while every one of them
                    // sat behind the script column.
                    Color.clear.onAppear {
                        InteractionTest.ramaPanelRect = g.frame(in: .global)
                    }
                })
            // §9 MODEL HONESTY: the plot says what its regions are from.
            // `Ramachandran.isMolProbityEquivalent` is false, and a reader
            // who took these for MolProbity contours would report an outlier
            // count nobody else can reproduce.
            Text(RamachandranPlot.caption(placed, models: models))
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
                .fixedSize(horizontal: false, vertical: true)
                // **THE CAPTION GETS THE CONTAINER'S WIDTH, NOT THE
                // SQUARE'S.**
                //
                // `maxWidth: side` was right while this view was only an
                // overlay, where the square IS the width. In the margin
                // panel the square shrinks to fit a quarter-height column
                // and the panel does not: the caption was being wrapped
                // to 130 pt inside a 264 pt column, which made it five
                // lines instead of three and pushed the §9 model-honesty
                // sentence — "published broad regions, not MolProbity
                // smoothed contours" — off the bottom. That line is the
                // one a reader most needs and the one a clip takes first.
                .frame(maxWidth: chrome ? side : .infinity,
                       alignment: .leading)
                // **MEASURED, NOT ESTIMATED.** See `onCaptionHeight`.
                .background(GeometryReader { cap in
                    Color.clear
                        .onAppear { onCaptionHeight(cap.size.height) }
                        .onChange(of: cap.size.height) { _, h in
                            onCaptionHeight(h)
                        }
                })
            // The panel's leftover height, put to work. See `outliers`.
            outliers
        }
    }

    private var plot: some View {
        Canvas { context, size in
            // The square, and the axes through 0°, which is where a reader
            // looks first to orient themselves.
            let frame = Path(CGRect(origin: .zero, size: size))
            context.stroke(frame, with: .color(swiftUIColour(theme.secondaryText)
                                                .opacity(0.5)), lineWidth: 1)
            var axes = Path()
            axes.move(to: CGPoint(x: size.width / 2, y: 0))
            axes.addLine(to: CGPoint(x: size.width / 2, y: size.height))
            axes.move(to: CGPoint(x: 0, y: size.height / 2))
            axes.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            context.stroke(axes, with: .color(swiftUIColour(theme.secondaryText)
                                               .opacity(0.25)), lineWidth: 1)
            for p in placed {
                // **Y IS FLIPPED ONCE, HERE.** `RamachandranPlot` returns
                // unit coordinates with the origin at the bottom left, as a
                // reader expects a plot to have; a view's origin is at the
                // top left. Flipping in both places is the sign error that
                // cancels in one of them only.
                let point = CGPoint(x: CGFloat(p.x) * size.width,
                                    y: (1 - CGFloat(p.y)) * size.height)
                let isSelected = selected.contains(p.residueIndex)
                let r: CGFloat = isSelected ? 4 : 2.5
                let dot = Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r,
                                                 width: r * 2, height: r * 2))
                let colour = Self.colour(for: p, selected: isSelected,
                                         theme: theme)
                context.fill(dot, with: .color(colour))
                if isSelected {
                    // A ring, so a selected point is legible on any ground
                    // and for a reader who cannot rely on hue.
                    context.stroke(Path(ellipseIn: CGRect(
                        x: point.x - r - 2, y: point.y - r - 2,
                        width: (r + 2) * 2, height: (r + 2) * 2)),
                        with: .color(swiftUIColour(theme.text)), lineWidth: 1.5)
                }
            }
        }
        .frame(width: side, height: side)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onEnded { value in
            let x = Double(value.location.x / side)
            // Back to the reader's orientation before hit-testing, so the
            // model never sees a view's coordinate system.
            let y = 1 - Double(value.location.y / side)
            guard let p = RamachandranPlot.hit(x: x, y: y, in: placed,
                                               radius: hitRadius),
                  let line = RamachandranPlot.statement(for: p, in: structure)
            else { return }
            onStatement(line)
        })
    }

    /// Outliers are marked by SHAPE and LUMINANCE as well as hue — about 8%
    /// of men have red-green colour vision deficiency, and an outlier a
    /// reader cannot see is the one finding this plot exists to show.
    static func colour(for p: RamachandranPlot.Placed, selected: Bool,
                       theme: Theme) -> Color {
        if selected { return swiftUIColour(theme.text) }
        switch p.region {
        case .outlier:
            return swiftUIColour(Palette.colour(hue: "red", step: .base)
                                 ?? theme.text)
        case .allowed:
            return swiftUIColour(Palette.colour(hue: "amber", step: .base)
                                 ?? theme.secondaryText)
        case .favoured:
            return swiftUIColour(theme.secondaryText)
        }
    }
}

/// **An annotation drawn where the thing it names is.**
///
/// Distinct from `ViewportLabelOverlay` on purpose. A residue label is a FACT
/// about the file — `LYS48/A` is in the coordinates. An annotation is the
/// user's own CLAIM, and `ANNOTATION.md` §2 turns on that difference: a
/// reader has to be able to tell which marks on a figure came from the data
/// and which came from a person. So an annotation carries the accent colour
/// and a dot on its anchor; a label is plain chrome.
/// **How tall the floating bottom strip actually is.**
///
/// The legend and the scale bar have to clear it, and the first version of
/// that clearance was a constant — `gridUnit * 17` — arrived at by adding up
/// the ribbon, the spacing and a guess at the command bar. It was short, and
/// the legend came out with its last line sliced off by the ribbon panel.
///
/// A number that has to agree with a layout it cannot see is a number that
/// drifts the first time either side is edited. This measures the strip and
/// hands the figure's furniture the real height.
/// **WHAT THE CHROME COVERS, MEASURED WHERE IT IS DRAWN.**
///
/// The canvas is full-bleed, so the figure runs under the glass margin and
/// the bottom strip. `Camera.viewportShift` needs to know how much of the
/// viewport they hide, and the two numbers are measured in two different
/// views from the one that applies them — the margin is docked by the shell,
/// the strip floats over the bottom of the panel, and the arithmetic belongs
/// where the viewport's own size is known.
///
/// A shared record rather than a chain of bindings, and deliberately the
/// only one: each value is written by a `GeometryReader` on the view it
/// describes, so neither can be a number somebody typed. 280 is what the
/// margin happens to measure today.
@MainActor
enum ChromeInsets {
    /// The docked margin on the right, 0 when it is hidden.
    static var trailing: CGFloat = 0 { didSet { apply() } }
    /// The floating strip along the bottom: the sequence panel, the readout
    /// and the command bar.
    static var bottom: CGFloat = 0 { didSet { apply() } }

    /// **THE FIGURE SITS IN THE MIDDLE OF WHAT YOU CAN SEE.**
    ///
    /// Marc, 2026-11-26: *"structure rotation center not in the middle of
    /// the canvas"*. The viewport is the whole window and the chrome covers
    /// its right and its bottom, so a figure framed about the viewport's
    /// centre sat about 140 px right of and 118 px below the middle of the
    /// visible rectangle, and pivoted there.
    ///
    /// His ruling, asked on the day, was to keep the figure full-bleed under
    /// the glass — `INTERFACE.md` §28, and the translucent panels sample
    /// what is behind them — and to move the camera's centre line instead.
    /// So the frustum shifts by half of what each inset hides. NDC is two
    /// units across, so a ratio of the full width IS the shift.
    ///
    /// Rotation is unaffected by design: `target` stays on the molecule, so
    /// an orbit still turns about the molecule rather than about a point
    /// beside it. Only where the picture lands moves.
    ///
    /// Called by the property observers above and by the viewport when it
    /// resizes, because all three of those change the answer and any one of
    /// them alone would leave it stale — which is how the two rectangles got
    /// out of step in the first place.
    static func apply() {
        guard let engine = CanvasWorkspace.Engine.current else { return }
        apply(to: engine)
    }

    /// **AND ONCE A FRAME, because the three callers above can all run
    /// before there is an engine to tell.**
    ///
    /// `apply()` reads `Engine.current`, which is set by the engine's first
    /// `apply(_:to:)`. The insets' observers and the viewport's `onAppear`
    /// fire during the first layout, before that, find no engine and
    /// return — and nothing calls again unless the window is resized. So
    /// the shift stayed at zero and the figure sat in the middle of the
    /// WINDOW, which is the defect this type exists to fix.
    ///
    /// Found on 2026-12-01 when the trackball change turned 1UBQ a
    /// different way and the gate's centring check failed at 126 pt off.
    /// It had been passing at 111 pt off against a tolerance of 115: the
    /// camera's shift read (0, 0) in the harness before any drag. The check
    /// allowed 8% of the viewport on the ground that an asymmetric
    /// molecule's centroid is "about 4% off", and the defect it guards is
    /// 11% here, so one orientation of one molecule fitted under it.
    ///
    /// The draw closure calls this. It is four divisions, and `Camera`'s
    /// equality includes the shift, so a frame that changes it also resets
    /// what was accumulated for the old one.
    ///
    /// **IN POINTS, FROM THE VIEW, and not from the drawable.** Marc,
    /// 2026-12-01, of 1.55: *"center point still changing on rotation, and
    /// structure moving"*. This divided the DRAWABLE by the backing scale
    /// to get the viewport's width in points, and the drawable is not the
    /// viewport: §2 renders a drag at 0.7×, so for as long as the mouse was
    /// down the width came out 30% short and the shift 43% too large. With
    /// the margin and the strip open that carried the whole figure about
    /// 60 pt left and 50 pt up when a drag began and back when it ended,
    /// and again each time the drag's resolution changed under it (which
    /// it no longer does: see `Engine.beginInteraction`). The camera's
    /// target never moved, which is why every check
    /// of the camera agreed that nothing was wrong.
    ///
    /// The gate's centring check measured the figure AT REST, where the
    /// two widths agree. `--dragtest` now reads where the pivot and the
    /// picture are while the button is held and the resolution falls.
    static func apply(to engine: CanvasWorkspace.Engine) {
        let size = engine.host.pointSize
        engine.camera.viewportShift = shift(
            trailing: trailing, bottom: bottom, viewport: size)
            ?? engine.camera.viewportShift
        // **AND THE SAME TWO NUMBERS REACH THE FRAMING.** The shift moves
        // the picture out from under the chrome; it does not make it
        // smaller, so a tall figure framed to the whole drawable was
        // centred correctly and still clipped. See `Engine.fitVisible`.
        // **AND WHEN THEY CHANGE, THE SCRIPT'S CAMERA IS RE-APPLIED.**
        //
        // These are written once a frame from the draw closure, which is
        // AFTER the script is first applied — so at load `applyCamera`
        // read a visible box of the whole window, framed `look at the
        // protein` to it, and the panels then covered what it left over.
        // 1HHO came up clipped on all four edges with the bar reading
        // 5 Å; without the `look at` line, which is framed by
        // `fitVisible` a frame later, the same molecule fitted at 10 Å.
        //
        // Re-applying is safe because the script IS the state: the walk
        // starts from `home` every time and a drag's own `turn`, `pan`
        // and `zoom` are lines in it, so nothing a person did is lost and
        // nothing accumulates. §1.
        //
        // Only on a real change, or this would fire every frame.
        let changed = engine.chromeTrailing != trailing
            || engine.chromeBottom != bottom
        engine.chromeTrailing = trailing
        engine.chromeBottom = bottom
        if changed { FileRequests.shared.chromeInsetsChanged += 1 }
    }

    /// The shift for a viewport of `viewport` POINTS with `trailing` and
    /// `bottom` points of it covered. Nil while the view has no size.
    static func shift(trailing: CGFloat, bottom: CGFloat,
                      viewport: CGSize) -> SIMD2<Float>? {
        guard viewport.width > 1, viewport.height > 1 else { return nil }
        return SIMD2(Float(-trailing / viewport.width),
                     Float(bottom / viewport.height))
    }
}

struct BottomStripHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// **MEASUREMENTS, DRAWN ON THE FIGURE.** `INTERFACE.md` open item 8.
///
/// A dashed line between the two atoms with the value at its midpoint, which
/// is what a binding-site figure is for and what GAWP reported in numbers
/// and drew not at all.
///
/// Built like `ViewportAnnotationOverlay` beside it: the same projection,
/// the same `TimelineView` so it follows the camera, the same
/// `allowsHitTesting(false)` so it never takes a click meant for the
/// molecule. Not depth-tested, which the labels are not either.
struct MeasurementOverlay: View {
    let structure: Structure
    /// **WHOLE RESULTS, NOT PAIRS.** A distance between two residues is a
    /// line between two centroids and carries no atom pair, so a view
    /// given only `pairs` drew nothing for the commonest measurement
    /// there is.
    let results: [MeasureResult]
    let camera: () -> Camera
    let theme: Theme

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { _ in
                let aspect = Float(geo.size.width / max(geo.size.height, 1))
                let placed = MeasurementLines.place(
                    results, in: structure, camera: camera(),
                    aspect: aspect)
                Canvas { context, size in
                    for p in placed {
                        var path = Path()
                        path.move(to: CGPoint(x: p.ax * size.width,
                                              y: p.ay * size.height))
                        path.addLine(to: CGPoint(x: p.bx * size.width,
                                                 y: p.by * size.height))
                        // Dashed, which is how every structural figure
                        // since the 1980s has drawn a distance that is not
                        // a bond. A solid line would read as a bond.
                        context.stroke(
                            path,
                            with: .color(swiftUIColour(theme.text)),
                            style: StrokeStyle(lineWidth: 1.5,
                                               dash: [4, 3]))
                    }
                }
                ForEach(Array(placed.enumerated()), id: \.offset) { _, p in
                    Text(p.text)
                        .font(.system(size: CGFloat(TypeScale.size(.caption)),
                                      weight: .medium,
                                      design: .monospaced))
                        .foregroundStyle(swiftUIColour(theme.chromeGround))
                        .padding(.horizontal, CGFloat(IconMetrics.gridUnit) / 2)
                        .background(Capsule()
                            .fill(swiftUIColour(theme.text)))
                        .position(x: p.midX * geo.size.width,
                                  y: p.midY * geo.size.height)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// **WHAT THE FILE SAYS ABOUT ITSELF, DRAWN ON THE FILE.**
///
/// Marc asked for this twice, and the second time was a bug report: *"the
/// annotation wiring … I am still not seeing these on the structure
/// itself"*. He was right. `DerivedAnnotations.all` has been computed on
/// every load since the sites row was built, and it reached the margin's
/// "what is here" list and the sequence panel's sites row — both of which
/// are BESIDE the figure. Nothing drew it ON the figure. The overlay that
/// looks like it should have (`ViewportAnnotationOverlay`, directly below)
/// draws `AssertedAnnotation`, which is layer ④, the user's own claims.
///
/// **A GLYPH, NOT A PILL.** The assertion overlay draws a capsule of text,
/// which is right for one or two claims an author made deliberately. A
/// kinase has twenty-odd derived sites, and twenty text capsules is the
/// Christmas tree `ANNOTATION.md` §9 opens by warning about. These are the
/// sites row's own alphabet — `S M L * + /` — in a small disc, so the two
/// surfaces name a site the same way and a reader who has learned one has
/// learned the other. Shape and not colour, for the same reason the sites
/// row chose it: a colour-blind reader loses nothing.
///
/// **AND THEY ARE INTERACTIVE**, which is the half that makes them worth
/// drawing. Hovering names the site and its criterion; clicking submits
/// `select <phrase>` — the SAME statement the margin's row submits, through
/// the same `onStatement`. §1 allows no other route into the scene, and it
/// is also what makes a click on a disulphide identical to typing
/// `select residues 6 and 127 of chain A`.
struct ViewportSiteOverlay: View {
    let structure: Structure
    let sites: [DerivedAnnotation]
    let camera: () -> Camera
    let theme: Theme
    var onStatement: (String) -> Void = { _ in }

    /// Which marker the pointer is on, by its index in `sites`.
    @State private var hovered: Int?

    /// The disc a marker draws, which is also the circle a click has to
    /// land in: one number, so the drawing and the hit test cannot drift.
    private var discRadius: CGFloat {
        CGFloat(IconMetrics.gridUnit) * 1.75 / 2
    }

    /// A marker sits this far ABOVE the point it names, so the glyph does
    /// not cover the atoms it is pointing at.
    private var lift: CGFloat { CGFloat(IconMetrics.gridUnit) * 1.5 }

    /// One marker ready to draw: which site it is, and where its disc goes.
    private struct Mark {
        let site: Int
        let centre: CGPoint
    }

    /// **ONE CANVAS, NOT A VIEW PER MARKER.**
    ///
    /// What was here built a `VStack` of `Text` and shapes for every
    /// marker, each with `.position`, `.onHover`, `.help` and
    /// `.onTapGesture`, inside `TimelineView(.animation)` — so every
    /// marker's subtree was rebuilt and diffed at display rate.
    ///
    /// **AND IT IS NOT WHY THE RELEASE HITCH WENT.** Being plain about
    /// that, because this rewrite was made on a wrong reading and the
    /// comment that justified it said the opposite.
    ///
    /// A sampler run during a 6VXX drag put 161 samples under
    /// `ForEachChild.updateValue`, with `ViewportSiteOverlay.marker`
    /// beneath them building `StrokeShapeView` — its largest nameable
    /// leaf. I read that as the 82 ms hitch at the end of the drag. It was
    /// not: it was the whole run's layout cost accumulated over three
    /// seconds, and with this overlay NOT MOUNTED AT ALL the hitch
    /// measured 81.9 ms, unchanged. The hitch was `MarginFoot`; see there.
    ///
    /// **WHY IT IS KEPT ANYWAY.** The 161 samples were real work, just not
    /// that work. `placeAnnotations` decides where twenty markers go in
    /// 0.2 ms and the view graph then rebuilt twenty subtrees per frame
    /// for the whole gesture. One `Canvas` is one node, and the drawing is
    /// a fill and a glyph per marker. It buys CPU during every drag rather
    /// than a number at the end of one, which is a smaller claim than the
    /// one this comment used to make.
    ///
    /// A `Canvas` is ONE node whatever it draws. The markers are drawn
    /// into it and hit-tested by point against the same centres.
    ///
    /// **AND `contentShape` IS THE DISCS ALONE.** A `Canvas` fills the
    /// viewport, so without that a click anywhere would be the overlay's
    /// and the figure would stop taking clicks — which is exactly what
    /// `InteractionTest.viewportTakesClick` exists to catch. The shape is
    /// the union of the marker circles, so a click that misses a marker
    /// reaches the figure underneath as it always did.
    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { _ in
                let marks = marks(in: geo.size)
                Canvas { context, _ in
                    for mark in marks { draw(mark, in: &context) }
                }
                .contentShape(discs(marks))
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        hovered = site(at: point, marks)
                    case .ended:
                        hovered = nil
                    }
                }
                .gesture(SpatialTapGesture().onEnded { tap in
                    guard let i = site(at: tap.location, marks) else { return }
                    let site = sites[i]
                    // **THROUGH THE SCRIPT, like every other click in this
                    // app.** Nil when the residues cross chains or have no
                    // author numbering, and then the marker is inert
                    // rather than writing a phrase that does not mean what
                    // it says.
                    if let phrase = site.phrase(in: structure) {
                        onStatement("select \(phrase)")
                    }
                })
                // The criterion, for a reader who wants to check the claim
                // rather than take it; `measure` froze its criteria for the
                // same reason. ONE tooltip for the overlay, naming whatever
                // the pointer is on, because a `Canvas` has no per-marker
                // view to hang one on.
                .help(tooltip)
            }
        }
    }

    /// Where every marker goes, and the harness's copy of the same points.
    private func marks(in size: CGSize) -> [Mark] {
        let aspect = Float(size.width / max(size.height, 1))
        // **KEYED BY INDEX, THROUGH THE TEXT.** `placeAnnotations` returns
        // what it could place, in depth order, and drops anything off
        // screen or behind the camera — so the result is NOT parallel to
        // the input and position cannot be used to find the site again.
        // The index is carried in the text and read back, which is ugly
        // and is the only thing the existing placer's `Placed` can carry.
        let groups = sites.enumerated().map {
            // A site that is a site FOR something is marked ON that thing.
            // `subject` is set for exactly those kinds, and for them the
            // subject is the first residue. See `placeAnnotations`.
            (text: String($0.offset),
             residues: $0.element.residues,
             anchor: $0.element.subject == nil
                 ? nil : $0.element.residues.first)
        }
        let placed = ViewportLabels.placeAnnotations(
            groups, in: structure, camera: camera(), aspect: aspect)
        let marks = placed.compactMap { p -> Mark? in
            guard let i = Int(p.text), i >= 0, i < sites.count else {
                return nil
            }
            return Mark(site: i,
                        centre: CGPoint(x: size.width * p.x,
                                        y: size.height * p.y - lift))
        }
        // Where they are, for the interaction harness: a marker is a
        // button over the figure, and a check that means to click the
        // FIGURE has to be able to miss them. See
        // `InteractionTest.viewportTakesClick`. These are now the markers
        // actually DRAWN rather than everything placed: one whose index
        // does not resolve is not on screen to be missed.
        InteractionTest.siteMarkerPoints = marks.map(\.centre)
        return marks
    }

    /// The union of the marker circles: the overlay's whole clickable area.
    private func discs(_ marks: [Mark]) -> Path {
        var path = Path()
        for mark in marks {
            path.addEllipse(in: CGRect(
                x: mark.centre.x - discRadius,
                y: mark.centre.y - discRadius,
                width: discRadius * 2, height: discRadius * 2))
        }
        return path
    }

    /// Which marker a point is on: the NEAREST whose disc contains it, so
    /// two that overlap resolve to the one a reader would say they clicked.
    private func site(at point: CGPoint, _ marks: [Mark]) -> Int? {
        var best: (site: Int, distance: CGFloat)?
        for mark in marks {
            let dx = point.x - mark.centre.x
            let dy = point.y - mark.centre.y
            let distance = (dx * dx + dy * dy).squareRoot()
            guard distance <= discRadius else { continue }
            if best == nil || distance < best!.distance {
                best = (mark.site, distance)
            }
        }
        return best?.site
    }

    /// What the tooltip says, for whichever marker the pointer is on.
    private var tooltip: String {
        guard let i = hovered, i >= 0, i < sites.count else { return "" }
        return "\(sites[i].label) — \(sites[i].evidence). "
             + "Click to select it."
    }

    /// One marker: the disc, its glyph, and the name when pointed at.
    ///
    /// **THE DISC DOES NOT MOVE WHEN THE NAME APPEARS.** The views this
    /// replaces were a `VStack` positioned at the point, so showing the
    /// label pushed the disc down by half a line at the moment the
    /// pointer arrived — the marker slid out from under the pointer. Here
    /// the disc stays on the point it names and the name is drawn above it.
    private func draw(_ mark: Mark, in context: inout GraphicsContext) {
        let site = sites[mark.site]
        let ink = Palette.colour(hue: "cyan", step: .light) ?? theme.text
        let on = hovered == mark.site
        let disc = Path(ellipseIn: CGRect(
            x: mark.centre.x - discRadius, y: mark.centre.y - discRadius,
            width: discRadius * 2, height: discRadius * 2))
        context.fill(disc, with: .color(
            on ? swiftUIColour(ink)
               : swiftUIColour(theme.chromeGround).opacity(0.72)))
        if !on {
            context.stroke(disc, with: .color(swiftUIColour(ink)),
                           lineWidth: 1)
        }
        context.draw(
            Text(site.kind.glyph)
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: .bold, design: .monospaced))
                .foregroundStyle(swiftUIColour(
                    on ? theme.chromeGround : ink)),
            at: mark.centre, anchor: .center)
        // The name only while the pointer is on it. Twenty labels at once
        // is the thing §9 warns about; one, under the pointer, is what a
        // reader asked for by pointing.
        guard on else { return }
        let resolved = context.resolve(
            Text(site.label)
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(theme.chromeGround)))
        let text = resolved.measure(in: CGSize(width: 400, height: 100))
        let padX = CGFloat(IconMetrics.gridUnit) / 2
        let padY = CGFloat(IconMetrics.gridUnit) / 4
        let box = CGRect(
            x: mark.centre.x - (text.width + padX * 2) / 2,
            y: mark.centre.y - discRadius
               - CGFloat(IconMetrics.gridUnit) / 4
               - (text.height + padY * 2),
            width: text.width + padX * 2,
            height: text.height + padY * 2)
        context.fill(Path(roundedRect: box, cornerRadius: box.height / 2),
                     with: .color(swiftUIColour(ink)))
        context.draw(resolved, at: CGPoint(x: box.midX, y: box.midY),
                     anchor: .center)
    }
}

struct ViewportAnnotationOverlay: View {
    let structure: Structure
    let annotations: [AssertedAnnotation]
    let camera: () -> Camera
    let theme: Theme

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { _ in
                let aspect = Float(geo.size.width / max(geo.size.height, 1))
                let groups = annotations.map {
                    (text: $0.text,
                     residues: Array($0.residueIndices(in: structure)))
                }
                let placed = ViewportLabels.placeAnnotations(
                    groups, in: structure, camera: camera(), aspect: aspect)
                ForEach(Array(placed.enumerated()), id: \.offset) { _, p in
                    annotation(p, in: geo.size)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func annotation(_ p: ViewportLabels.Placed,
                            in size: CGSize) -> some View {
        let accent = Palette.colour(hue: "amber", step: .base) ?? theme.text
        return VStack(spacing: CGFloat(IconMetrics.gridUnit) / 4) {
            Text(p.text)
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(theme.chromeGround))
                .padding(.horizontal, CGFloat(IconMetrics.gridUnit) / 2)
                .padding(.vertical, CGFloat(IconMetrics.gridUnit) / 4)
                .background(
                    Capsule().fill(swiftUIColour(accent)))
            // THE DOT IS WHAT MAKES IT POINT AT SOMETHING. Without it the
            // pill floats over the molecule naming nothing in particular,
            // which is how a caption becomes decoration.
            Circle()
                .fill(swiftUIColour(accent))
                .frame(width: CGFloat(IconMetrics.gridUnit) / 2,
                       height: CGFloat(IconMetrics.gridUnit) / 2)
        }
        .position(x: size.width * p.x,
                  y: size.height * p.y
                     - CGFloat(IconMetrics.gridUnit) * 1.5)
    }
}

/// A SPREADSHEET OF MEASUREMENTS. `INTERFACE.md` §8's Sheet workspace.
///
/// The tab appears only when the session has rows for it, so this is never an
/// empty panel — and until now it never appeared at all, because the app had
/// no way to measure: `LoadDefaults.evaluate` lived inside `gawp-cli`, an
/// executable no other target can import.
///
/// EVERY ROW CARRIES ITS FROZEN RECORD. `SYMMETRY_MAPS.md` §3 makes a
/// measurement a claim with a date and a method attached, not a number: 27.47
/// Å means nothing without "centroid to centroid" beside it, because the same
/// two residues measured atom-to-atom give a different answer and both are
/// correct. A table of bare numbers would be the most quotable dishonest
/// surface in the whole app — numbers are what people copy into papers.
struct SheetWorkspace: View {
    let measurements: [MeasureResult]
    let theme: Theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                ForEach(Array(measurements.enumerated()), id: \.offset) { i, m in
                    row(m, striped: i.isMultiple(of: 2))
                }
            }
            .padding(CGFloat(IconMetrics.gridUnit))
        }
    }

    private var header: some View {
        HStack(spacing: CGFloat(IconMetrics.gridUnit)) {
            Text("measurement").frame(maxWidth: .infinity, alignment: .leading)
            Text("value").frame(width: 110, alignment: .trailing)
            Text("method").frame(width: 190, alignment: .leading)
        }
        .font(.system(size: CGFloat(TypeScale.size(.caption)),
                      weight: .semibold))
        .foregroundStyle(swiftUIColour(theme.secondaryText))
        .padding(.vertical, CGFloat(IconMetrics.gridUnit / 2))
    }

    private func row(_ m: MeasureResult, striped: Bool) -> some View {
        HStack(spacing: CGFloat(IconMetrics.gridUnit)) {
            Text(m.subject)
                .frame(maxWidth: .infinity, alignment: .leading)
            // RIGHT-ALIGNED AND MONOSPACED, so a column of numbers lines up
            // on its decimal point. A ragged column is read wrong.
            Text(Self.value(m))
                .font(.system(size: CGFloat(TypeScale.size(.body)),
                              design: .monospaced))
                .frame(width: 110, alignment: .trailing)
            // The method, never omitted. See the type's note above.
            Text(m.criteria.isEmpty ? m.frozen : m.criteria)
                .foregroundStyle(swiftUIColour(theme.secondaryText))
                .frame(width: 190, alignment: .leading)
        }
        .font(.system(size: CGFloat(TypeScale.size(.body))))
        .foregroundStyle(swiftUIColour(theme.text))
        .padding(.vertical, CGFloat(IconMetrics.gridUnit / 2))
        .background(striped ? swiftUIColour(theme.chip).opacity(0.4)
                            : Color.clear)
    }

    /// The number, or the count when a measurement is a set rather than one
    /// value — `measure the hydrogen bonds in X` has no single number, and
    /// printing one would invent it.
    static func value(_ m: MeasureResult) -> String {
        if let v = m.value { return String(format: "%.2f", v) }
        return "\(m.count)"
    }
}

/// STEPPING THROUGH THE MODELS OF AN ENSEMBLE. `INTERFACE.md` §8's Timeline.
///
/// The tab appears only when a structure carries more than one model, so this
/// is never an empty panel — and it never appeared at all, because nothing
/// set `frameCount`, even for 1D3Z: a committed fixture with **ten models**
/// that GAWP has always loaded and always drawn overlaid.
///
/// AN NMR ENSEMBLE IS FRAMES. A molecular-dynamics trajectory needs a binary
/// reader GAWP does not have; ten NMR models need nothing at all. `show model
/// 3` already parses, already resolves to exactly one tenth of 1D3Z's atoms,
/// and the renderer already restricts to it.
///
/// EVERY STEP WRITES A SCRIPT LINE, because §1 allows no other kind of state
/// change. A slider that silently swapped conformers would produce a figure
/// whose script cannot say which one it shows — and for an ensemble that is
/// not a detail: the ten models differ, and a paper citing "the structure"
/// without saying which model is citing something that does not exist.
struct TimelineWorkspace: View {
    let frames: Int
    @Binding var current: Int
    let theme: Theme
    var onStatement: (String) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading,
               spacing: CGFloat(IconMetrics.gridUnit)) {
            Text("\(frames) models")
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
            HStack(spacing: CGFloat(IconMetrics.gridUnit / 2)) {
                ForEach(1...max(frames, 1), id: \.self) { n in
                    Button {
                        current = n
                        // The script line, not a private state change.
                        onStatement("show model \(n) as cartoon")
                    } label: {
                        Text("\(n)")
                            .font(.system(
                                size: CGFloat(TypeScale.size(.body)),
                                design: .monospaced))
                            .frame(minWidth: CGFloat(IconMetrics.gridUnit * 3))
                            .padding(.vertical,
                                     CGFloat(IconMetrics.gridUnit / 2))
                            .background(
                                RoundedRectangle(cornerRadius:
                                    CGFloat(IconMetrics.gridUnit / 2))
                                    .fill(n == current
                                          ? swiftUIColour(theme.accent)
                                              .opacity(0.35)
                                          : swiftUIColour(theme.chip)))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(swiftUIColour(theme.text))
                }
            }
            // ALL TEN AT ONCE IS ALSO AN ANSWER, and the honest default: an
            // NMR ensemble's spread IS the measurement, and a viewer that
            // only ever showed one model would hide what the experiment
            // actually determined.
            Button("show all models") {
                current = 0
                onStatement("show the protein as cartoon")
            }
            .buttonStyle(.plain)
            .font(.system(size: CGFloat(TypeScale.size(.caption))))
            .foregroundStyle(swiftUIColour(theme.accent))
        }
        .padding(CGFloat(IconMetrics.gridUnit * 2))
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: .topLeading)
    }
}

/// §4 rule ②'s scale, in the viewport.
///
/// **The exporter has drawn a legend since Phase 2 and the viewport never
/// did.** Colouring by B-factor on screen gave a rainbow with nothing to read
/// it by, and the exported PNG then carried a scale the author had never
/// seen. `RENDERER.md`'s architecture is *"the viewport IS the render"*; a
/// legend that appears only on the way out is that claim being false in the
/// one place a reader would notice.
///
/// Content, not chrome — so unlike the selection chip and the scale bar it
/// takes the corner the figure puts it in, and the chip moves up to make
/// room.
struct ViewportLegendOverlay: View {
    let legend: Legend
    let theme: Theme

    /// **EVERY ENTRY, ALWAYS.**
    ///
    /// Marc, 2026-12-04: *"all eleven should be visible at all times"*.
    ///
    /// This showed eight and wrote `+11 more — export to see them all`
    /// underneath. On a kinase that meant eleven KLIFS motifs painted on
    /// the figure with nothing on screen able to name any of them, and
    /// the instruction to go and export the file to find out. A key that
    /// lists some of its own entries is not a key; §4 rule ② is not
    /// satisfied by a promise that the information exists elsewhere.
    ///
    /// The old cap was there because "a 60-chain capsid coloured by chain
    /// would otherwise paper the viewport", which is true of ONE COLUMN.
    /// Flowed into columns it is not: nineteen motifs take two short
    /// columns in the corner, and sixty chains take six narrow ones,
    /// because a chain's label is a single letter.
    static let rowsPerColumn = 10

    private func row(_ entry: Legend.Entry, unit: CGFloat) -> some View {
        HStack(spacing: unit / 2) {
            RoundedRectangle(cornerRadius: unit / 4)
                .fill(swiftUIColour(entry.colour))
                .frame(width: unit * 1.5, height: unit)
            Text(entry.label)
                .font(.system(size: CGFloat(TypeScale.size(.secondary)),
                              design: .monospaced))
                .foregroundStyle(swiftUIColour(theme.text))
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    /// The entries in column order, each column at most `rowsPerColumn`
    /// long. Down one column and on to the next, which is how a reader
    /// expects a list to run.
    private var columns: [[Legend.Entry]] {
        stride(from: 0, to: legend.entries.count, by: Self.rowsPerColumn)
            .map { start in
                Array(legend.entries[start ..<
                    min(start + Self.rowsPerColumn, legend.entries.count)])
            }
    }

    var body: some View {
        let unit = CGFloat(IconMetrics.gridUnit)
        VStack(alignment: .leading, spacing: unit / 2) {
            Text(legend.title)
                .font(.system(size: CGFloat(TypeScale.size(.secondary)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(theme.text))
            HStack(alignment: .top, spacing: unit * 2) {
                ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                    VStack(alignment: .leading, spacing: unit / 2) {
                        ForEach(Array(column.enumerated()), id: \.offset) {
                            _, entry in
                            row(entry, unit: unit)
                        }
                    }
                }
            }
            if let note = legend.note {
                // **BOUNDED, so the key cannot eat the figure.**
                //
                // A bare `Text` has no width to respect, so SwiftUI gave
                // the note one long line and the box grew to hold it. On
                // 6VXX that is three clauses at once -- 18 chains wrapping
                // a 12-colour palette, a motif, and the motif sharing a
                // colour with chain C -- and the legend covered most of
                // the viewport's width, over the molecule it explains.
                //
                // The exporter wraps at half the figure for the same
                // reason. This is the same policy on the screen, which
                // `RENDERER.md` asks for outright: the viewport IS the
                // render, and a legend shaped one way on screen and
                // another in the file is that claim being false.
                Text(note)
                    .font(.system(size: CGFloat(TypeScale.size(.secondary))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: unit * 45, alignment: .leading)
            }
        }
        .padding(unit)
        .background(
            RoundedRectangle(cornerRadius: unit / 2)
                .fill(swiftUIColour(theme.chromeGround).opacity(0.9)))
        .padding(unit * 1.5)
    }
}

// **`ContextBarView` WAS HERE**, interface concept C: one row under the
// title bar whose contents changed with the selection, and the surface that
// took over from the structure badge.
//
// Marc deleted the bar on 2026-11-25 and the view stopped being composed
// that day. It was left in the file along with `ContextBar.model`, which
// built the `Model` it drew, and the comment above the layout said the pair
// "stay". Nothing drew it for the four builds after that, and TWO TESTS
// ASSERTED EXACTLY THAT: one in `AppSurfaceTests` and one in
// `ChromeToggleTests`, each reading this file for a construction of the view
// and requiring its absence. So the tree held a 103-line view and
// guaranteed in the same breath that nobody built it. Both now require the
// DECLARATION to be absent too, which is the form dead code sitting here
// cannot satisfy.
//
// Those needles are not spelled out in this comment, deliberately: quoting
// one here would put it in the file the tests read, and a guard whose needle
// appears in its own haystack cannot fail. The same trap as the
// colour-vision caveat, approached from the other side.
//
// Its two rules live on the line that replaced it: the row is always
// occupied, whatever is in it (Marc, 2026-11-22: "main viewer panel should
// always stay the same full size" — a figure that reflows while you look at
// it cannot be compared with the last one), and every control writes a
// statement rather than setting state.


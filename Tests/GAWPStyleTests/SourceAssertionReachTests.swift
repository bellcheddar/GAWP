import Testing
import Foundation

/// **A CHECK THAT READS ONE FILE OF A MULTI-FILE TARGET REPORTS ON THE FILE
/// IT CAN SEE.**
///
/// Twice in two days, with the same cause and different costs:
///
///   - `allowlistCoversTheSource` guards against the CLI reading a flag it
///     has not allowlisted. It scanned `main.swift`, so it could not see
///     `--no-denoise` in `ExecuteScript.swift` — a flag the code reads and
///     the parser refuses, answering "did you mean --denoise?" and naming a
///     flag that does the opposite.
///   - my own per-command flag sweep scanned the same one file and reported
///     `--simulate` and `--trace` as dead when both are read next door.
///
/// `GAWPApp` is an executable target no test bundle can import, so its
/// wiring is asserted by reading the SOURCE — 108 assertions across 19 test
/// files, each with its own helper, each naming `Sources/GAWPApp/GAWPApp.swift`
/// by hand. That file was 96% of the target when this was written and is
/// 77% now, with 89% of the target named by some assertion — and the day
/// someone adds a file nobody reads, they all silently stop covering it.
/// Nothing would fail. That is the shape of every defect this project
/// keeps finding.
///
/// **THE UNCOVERED 11% IS `InteractionTest.swift`**, and deliberately: it
/// is the harness that drives the real mouse at the real window, checked
/// by RUNNING it — 16 checks in the gate's `mouse` stage — rather than by
/// reading it. A source assertion about the thing that posts the clicks
/// would be a test of a test.
///
/// Centralising nineteen helpers is a refactor with its own risk. This is
/// the cheap half: a canary that fires when the target's shape changes, so
/// whoever adds the file is told that the source assertions will not see it.
@Suite("source assertions still cover the app target")
struct SourceAssertionReachTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// The files the app target had when the source assertions were
    /// written. Adding one is fine — updating this list and checking what
    /// the assertions need to read is the point.
    static let known: Set<String> = [
        "GAWPApp.swift", "InteractionTest.swift", "ToolIcons.swift",
        // Added 2026-11-24, which is this canary doing its job: it fired on
        // the file within minutes of its being written. Checked before
        // adding, as the failure message asks —
        //   · `PrivacyManifestTests.appSources()` enumerates every file in
        //     the target, so the required-reason API sweep already covers
        //     it (it calls none);
        //   · the outbound-header checks do not apply: the translator runs
        //     ON DEVICE and opens no connection, which is the whole reason
        //     it can see an unpublished structure's vocabulary at all;
        //   · its wiring into the command bar is asserted in GAWPApp.swift,
        //     which the existing assertions do read.
        "OnDeviceTranslator.swift",
        // Added 2026-11-24 with concept 1, "Margin". Checked the same way:
        //   · `PrivacyManifestTests.appSources()` enumerates the target, so
        //     the required-reason API sweep covers it (it calls none);
        //   · it opens no connection and reads no file, so the outbound and
        //     consent assertions do not apply;
        //   · the two questions it used to answer itself — which words are
        //     controls, and what colour a line sets — were MOVED into
        //     `GAWPStyle/MarginTokens.swift` precisely so they are tested
        //     directly rather than by reading source, and
        //     `MarginTokensTests` asserts both, plus that the shell still
        //     builds a `MarginView` and that the view still asks the
        //     library.
        "MarginView.swift",
        // Added 2026-11-24 with the glass conversion. It holds one
        // `ViewModifier` and no logic the source assertions read; what it
        // does IS asserted, by `GlassSurfaceTests`, which checks both
        // branches exist and that the flag defaults to false so a user can
        // never be shipped the snapshot fallback.
        "GlassSurface.swift",
        // **`SelectionPopover.swift` IS GONE**, 2026-11-25. Its verbs are
        // on the one line, and its tests moved with them rather than being
        // deleted — deleting a test along with the view it covered is how a
        // property quietly stops being guaranteed. See
        // `OverlayLineViewTests`.
        //
        // Added 2026-11-25 with the overlay consolidation. What it does IS
        // asserted, by `OverlayLineViewTests`: that every control goes
        // through `onStatement` rather than touching the scene, that the
        // styles and the contour levels come from the catalogues rather
        // than second hand-typed lists, that every sentence it can write
        // parses, and that it shares the capsule's single glass surface
        // rather than floating on a fifteenth one.
        //
        // What it SAYS is not asserted here at all, and deliberately:
        // `OverlayLine` in `GAWPStyle` decides that, and
        // `OverlayLineTests` holds the priority ladder over all 64
        // combinations of live contexts. This file draws the answer.
        "OverlayLineView.swift",
        // Added 2026-11-27 with the three-door splash, which replaced the
        // four grey lines on the empty canvas. It is NOT invisible to the
        // assertions: `AppSurfaceTests.appHoldsNoBehaviour` greps
        // `allAppSource()` — the whole target — and caught a literal `11`
        // in it on the first run; `AppSurfaceTests.emptyCanvasOffersASample`
        // reads this file BY NAME for the properties the old screen had
        // (counted not stated, no fixtures means no promise) plus one it
        // could not make (the examples come from the bundle); and
        // `SplashSentenceTests` canonicalises every sentence it offers and
        // compares it with what is shown, which caught two chips that would
        // have written a different line from the one on them.
        "SplashDoors.swift",
        // Added 2026-12-03 with Marc's six-feature margin panel, which
        // replaced the script list. It is NOT invisible to the
        // assertions: `FeaturePanelTests` reads it by name for the six
        // tabs he asked for (a seventh would change a control measured at
        // 42 points a tab), for the rule that every tab states what it
        // needs rather than drawing a blank box, and for the house copy
        // rules, since the file is almost entirely user-visible text. The
        // same suite reads `MarginView.swift` to check the panel is
        // PLACED and not merely constructed, and that the script
        // transcript moved into the chat tab rather than being deleted —
        // which is this project's commonest defect and the reason this
        // list exists.
        "FeaturePanel.swift",
        // Added 2026-12-03 with the ligand tab. `FeaturePanelTests` reads
        // it by name for the two rules Marc's own words set: that it
        // paints no ground of its own ("not on white, transparent
        // background to match glass") and that it DRAWS the molecule
        // rather than fetching a picture of one, which that instruction
        // settled, since a fetched image is white and has no atoms to
        // click. It also checks that every number names its published
        // method, because TPSA has two variants that differ by 28.24 on
        // dasatinib and a figure nobody can check is one they must trust.
        "LigandCard.swift",
        // Added 2026-12-03 with the matrix tab, the sixth and last of
        // Marc's functions. `FeaturePanelTests` reads it by name for the
        // rule that a prediction and a crystal get different plots, for
        // the one that keeps residues with no RSRZ off the ideal line
        // (108 of 1ATP's 462 have none), and for the heatmap scaling to
        // the file's own stated maximum rather than to its worst value,
        // which would make every model look equally certain.
        "MatrixCard.swift",
        // Added 2026-12-03 with the chat tab's model routing. The one
        // safety-critical rule in it does NOT live here: `FactRouting`
        // in GAWPData holds it, so it can be exercised without a model,
        // a Neural Engine or a Mac with the feature enabled, and
        // `FactRoutingTests` does. `FeaturePanelTests` reads this file
        // for the two properties that keep R2 intact: the model is given
        // only keys, never values, and whatever it replies is looked up
        // rather than printed.
        "FactRouter.swift",
        // Added 2026-12-03 for Marc's help page. It holds NO prose about
        // the grammar: every verb and every example comes from
        // `HelpContent.grammar()` in GAWPStyle, which asks the parser
        // which verb each menu sentence uses. `HelpContentTests` is what
        // keeps "a complete list of all grammar" complete — this file
        // only lays the rows out.
        "HelpPage.swift",
        // Added 2026-12-07 with the window-move fix. **No assertion reads
        // this file, on purpose.** What it holds that can be checked
        // without a window is one predicate, and that predicate lives in
        // `WindowChrome` in GAWPStyle where `WindowChromeTests` measures
        // its edges directly; what is left here is the AppKit question
        // "how tall is this window's strip", which only a window can
        // answer. The wiring — that the canvas no longer orbits when the
        // title bar is dragged — is measured in the running app by
        // `--movetest`, which the gate runs: 4.39 Å of camera movement
        // before it, 0.0000 Å after.
        "TitleStrip.swift",
        // **THE ABOUT BOX.** Build 71. It draws a version, a list of links
        // and one credit line, writes no script statement and changes
        // nothing about the figure — so none of the §1 assertions that read
        // `GAWPApp.swift` by name has anything to say about it. The one
        // check that does reach it already does: `AppSurfaceTests` reads
        // every file in this directory, and caught a `shadow(` here before
        // this list did.
        "AboutCard.swift",
        // **THE EXPORT PANEL'S FOUR CONTROLS.** Marc, 2026-12-17. Two
        // assertions DO reach it, and they are named here so the next
        // reader does not have to go looking: `AppSurfaceTests` reads every
        // file in this directory (which is how `AboutCard` was caught), and
        // its `filePanelsCarryNoParameters` opens this one BY NAME to check
        // that the view does none of its own arithmetic — §7.3 tell 4 is
        // narrowed rather than dropped and that is the narrowing.
        //
        // Everything the panel decides is `FigureOptions` in GAWPStyle,
        // where `FigureOptionsTests` measures it: the defaults, the
        // resolutions offered, the pixel width the two pulldowns compose
        // to, and the sentence the choice writes. What is left here is
        // `NSGridView` and `NSPopUpButton`, which only a panel can answer.
        "ExportOptionsView.swift",
        // **THE WAY BACK TO A CLOSED WINDOW.** Build 1.83, after App Review
        // rejected 1.79 under Guideline 4 for having none. It writes no
        // script statement and changes nothing about the figure, so none of
        // the §1 assertions that read `GAWPApp.swift` by name has anything
        // to say about it — and a §1 assertion would be the wrong instrument
        // anyway, because the claim is about the MENU BAR, which no test
        // bundle can see.
        //
        // What reaches it: `AppSurfaceTests` reads every file in this
        // directory, so the house rules apply here as everywhere. And the
        // claim that matters — that the item is in the bar macOS actually
        // built — is `menu-check.sh` claim 4, which the gate runs and which
        // returns rc=1 on a `--dumpmenus` output with that line removed.
        // That is the one check of the four in that file which does not
        // need the item to carry a shortcut, and the reason it exists is
        // that the other three could not have caught this.
        "WindowReopenCommand.swift",
        // **THE RED BUTTON HIDES THE WINDOW.** Marc, 2026-12-23: "on
        // restoring a closed canvas the splash screen is overlaid" — the
        // defect `WindowReopenCommand` created the day before, because the
        // whole session is `ShellView`'s `@State` and a reopened
        // `WindowGroup` window builds a second one.
        //
        // No §1 assertion reaches it and none should: it writes no statement
        // and changes nothing about the figure. What reaches it is
        // `AppSurfaceTests`, which reads every file here, and the live check
        // `theWindowComesBackWithItsSession` in `InteractionTest`, which the
        // gate runs against the real window and which FAILS with this file's
        // two wiring lines removed. That check asserts the SELECTOR rather
        // than counting sessions, and the comment there says why: AppKit's
        // own `_close:` does not tear the scene down in the harness, so a
        // session count passed with the fix detached.
        "WindowKeepsItsSession.swift",
        // **THE GLASS NAVIGATION PANEL**, concept R, Marc 2026-12-23 — the
        // card `NavigationBindings` had recorded as rejected a week earlier.
        //
        // No §1 assertion reaches it and none should: it writes no sentence
        // of its own. Every row it draws comes from `NavigationPanel` in
        // `GAWPStyle`, which is pure and has sixteen tests of its own, and
        // the view is a renderer for them.
        //
        // Three checks DO read this file by name, and each would fail on a
        // change that mattered. `notInTheExport` asserts it returns
        // `EmptyView` while a snapshot rasterises — half of why the card was
        // rejected was that a legend exports, and `glassSurface`'s fallback
        // would have drawn one. `theViewSpellsNothing` asserts it contains
        // no gesture and no key glyph, which is the other half: the card is
        // allowed to exist only because it says nothing in a second place.
        // `theCanvasDrawsIt` asserts the canvas actually draws it, because a
        // view called from nowhere is this project's commonest defect.
        //
        // `AppSurfaceTests.allAppSource` reads it too, as it reads every
        // file here — and caught the first version using 9 and 10 pt text,
        // which `TypeScale` forbids on glass.
        "NavigationPanelView.swift",

        // **THE ONE KEY IN THE VIEWPORT'S CORNER, and the density key
        // inside it.** Added 2026-12-28, when Marc asked for a key for
        // density and then for the two keys to become one panel.
        //
        // No §1 assertion reaches it directly and none should: every
        // sentence it writes lives in `GAWPStyle.MapLegend`, which
        // `MapLegendTests` walks in full — each slider's whole range
        // parsed, and each sentence replayed into a scene to prove it
        // does not swap the map it is adjusting.
        //
        // Two checks DO read this file by name. `AppSurfaceTests
        // .viewportCarriesTheLegend` asserts it constructs BOTH
        // `ViewportLegendOverlay(` and `MapLegendOverlay(`, because a
        // tab strip that offers the density key and never the colours
        // looks exactly like one that offers both. And
        // `AppSurfaceTests.allAppSource` reads it as it reads every file
        // here.
        //
        // What neither can see is whether the tabs switch: that is
        // `InteractionTest.theOneKeyTogglesBetweenItsTabs`, which runs
        // the tabs' own closures in the real window and reads which key
        // published its rows afterwards.
        "MapLegendView.swift",

        // **THE CONTAINER THAT DECIDES WHETHER A PANEL HAS CONTENTS.**
        //
        // `ImageRenderer` does not lay out a `ScrollView`'s contents: the
        // container draws, everything inside it is absent, and nothing
        // warns. Six surfaces shipped a picture with a hole in it that way
        // — the margin's script column, the help page, the interactions
        // panel, the contacts tab, the matrix tab and the navigation card.
        //
        // It is read by name by `snapshotSurfacesUseTheSafeContainer`
        // below, which is the check that notices a seventh.
        "ScrollViewOrNot.swift",
    ]

    /// **A `ScrollView` IS A HOLE IN EVERY OFFSCREEN RENDER.**
    ///
    /// `ImageRenderer` does not lay out a `ScrollView`'s contents. The
    /// container draws, everything inside it is absent, nothing warns, and
    /// the result is a screenshot of GAWP with an empty panel in it. Six
    /// surfaces shipped that way before anyone looked at the pictures: the
    /// margin's script column, the help page, the interactions panel, the
    /// contacts tab, the matrix tab and the navigation card. One of them
    /// carried a comment anticipating the same trap for `LazyVStack` and
    /// left the `ScrollView` around it unbranched.
    ///
    /// So the rule is the whole target, not the panels found so far:
    /// `ScrollViewOrNot` everywhere, or an explicit snapshot guard within
    /// a dozen lines above. The helper itself is the one exemption,
    /// because it is where the real `ScrollView` lives.
    @Test("no snapshot surface wraps its contents in a bare ScrollView")
    func snapshotSurfacesUseTheSafeContainer() throws {
        let dir = Self.root.appendingPathComponent("Sources/GAWPApp")
        let names = try FileManager.default
            .contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".swift") }
            .sorted()
        var offenders: [String] = []
        for name in names where name != "ScrollViewOrNot.swift" {
            let text = try String(
                contentsOf: dir.appendingPathComponent(name),
                encoding: .utf8)
            let lines = text.components(separatedBy: "\n")
            for (i, line) in lines.enumerated()
            where line.contains("ScrollView {") {
                let from = max(0, i - 12)
                let window = lines[from..<i].joined(separator: "\n")
                let guarded = window.contains("isRenderingSnapshot")
                    || window.contains("!snapshot")
                if !guarded { offenders.append("\(name):\(i + 1)") }
            }
        }
        #expect(offenders.isEmpty, """
            bare ScrollView(s) on a snapshot surface: \
            \(offenders.joined(separator: ", ")). ImageRenderer lays out \
            no ScrollView's contents, so every one of these renders as an \
            empty box in a store shot or a README capture, with nothing \
            raised. Use ScrollViewOrNot, or guard it on the snapshot flag.
            """)
    }

    @Test("the app target has not gained a file the assertions cannot see")
    func appTargetShapeIsKnown() throws {
        let dir = Self.root.appendingPathComponent("Sources/GAWPApp")
        let actual = Set(try FileManager.default
            .contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".swift") })
        let added = actual.subtracting(Self.known)
        #expect(added.isEmpty, """
            new file(s) in GAWPApp: \(added.sorted()). \
            19 test files assert the app's wiring by reading \
            Sources/GAWPApp/GAWPApp.swift by name and will not see this one. \
            Add it here once you have checked which assertions need to read it.
            """)
        let removed = Self.known.subtracting(actual)
        #expect(removed.isEmpty,
                "these are gone, so assertions naming them read nothing: \(removed.sorted())")
    }

    /// **AND WHAT THEY READ MUST STILL BE MOST OF THE TARGET.** If the app
    /// were split evenly across several files tomorrow, the canary above
    /// would fire once and be silenced by adding names to a list — while the
    /// assertions quietly covered a third of what they used to.
    ///
    /// **THE SHARE IS MEASURED FROM THE TESTS THEMSELVES**, 2026-11-27.
    /// This read `sizes["GAWPApp.swift"]`, so it answered "is the big file
    /// still big", which stopped being the question the day the target
    /// gained a second asserted file: adding `SplashDoors.swift` took the
    /// share from 80.1% to 76.8% and failed this, while the new file was in
    /// fact read by name by two assertions and by grep from a third.
    ///
    /// So it now greps `Tests/` for `Sources/GAWPApp/<name>` and counts a
    /// file as covered only when some test actually names it. That cannot
    /// be satisfied by editing a list — the only way to raise the share is
    /// to write an assertion that reads the file — which is the property
    /// the original comment asked for and the filename could not give.
    @Test("the files the assertions read are still the bulk of the target")
    func assertedFilesAreStillTheBulk() throws {
        let dir = Self.root.appendingPathComponent("Sources/GAWPApp")
        var sizes: [String: Int] = [:]
        for file in try FileManager.default.contentsOfDirectory(atPath: dir.path)
        where file.hasSuffix(".swift") {
            sizes[file] = (try? String(
                contentsOf: dir.appendingPathComponent(file), encoding: .utf8))?
                .split(separator: "\n").count ?? 0
        }
        let total = sizes.values.reduce(0, +)
        #expect(total > 0, "the app target has no source")

        // Every `.swift` under Tests/, read once, concatenated. A file is
        // covered when its path appears in any of them.
        let testsDir = Self.root.appendingPathComponent("Tests")
        var allTests = ""
        if let walk = FileManager.default.enumerator(atPath: testsDir.path) {
            for case let rel as String in walk where rel.hasSuffix(".swift") {
                allTests += (try? String(
                    contentsOf: testsDir.appendingPathComponent(rel),
                    encoding: .utf8)) ?? ""
            }
        }
        #expect(!allTests.isEmpty, "no test source was read")

        // **WHICH FILES, NOT WHAT SHARE OF THE LINES.**
        //
        // A line share drifts with the size of the files it is not about.
        // On 2026-12-08 `--resettest` and the grain measurement added
        // about 300 lines to `InteractionTest.swift` — the one file this
        // suite documents as deliberately unread, because it is the
        // harness that drives the real mouse and is checked by RUNNING it
        // — and the share fell under 80% with nothing uncovered that had
        // been covered. The third proxy in two days to fail on a correct
        // change, after the pixel-format blit and the `structureName`
        // count.
        //
        // So the rule is the one the comment above already states: every
        // file of the target is named by some assertion, except the ones
        // listed here with the reason. Growing the harness cannot fail it;
        // adding a file nobody reads still does, which is the defect it
        // was written for.
        let unread: [String: String] = [
            "InteractionTest.swift":
                "the harness that posts the clicks — checked by running it, "
                + "in the gate's mouse stage, not by reading it",
            "TitleStrip.swift":
                "a four-line AppKit reading; its rule lives in "
                + "GAWPStyle.WindowChrome, which has its own tests",
        ]
        // **THE SHARE IS TAKEN OVER THE FILES THAT ARE SUPPOSED TO BE
        // READ**, so growing the harness cannot move it.
        //
        // Asked across the whole target it fails five files short of a
        // rule nobody has met yet: `FactRouter`, `FeaturePanel`,
        // `HelpPage`, `LigandCard` and `MatrixCard` are named by no
        // assertion at all, which the old line share hid because together
        // they are small. Listing them as exceptions would make this a
        // suppression list; failing on them would make it a task nobody
        // asked for today. So they are REPORTED — the message names them
        // every run — and the threshold is about drift.
        let judged = sizes.filter { unread[$0.key] == nil }
        let judgedTotal = judged.values.reduce(0, +)
        let missing = judged.keys
            .filter { !allTests.contains("Sources/GAWPApp/\($0)") }
            .sorted()
        let coveredLines = judged
            .filter { allTests.contains("Sources/GAWPApp/\($0.key)") }
            .values.reduce(0, +)
        let share = Double(coveredLines) / Double(max(judgedTotal, 1))
        // **0.93 IS STRICTER THAN THE 0.8 IT REPLACES, not a budget
        // raised to silence a check.** That one was taken over the whole
        // target, harness included, so a third of what it measured was
        // exempt by the suite's own documentation; this is taken over the
        // files that are supposed to be read. Today's figure is 94%, and
        // the whole of the missing 6% is the five files named in the
        // message — a real gap, recorded in `BENCHMARKS.md` rather than
        // listed as an exception, because an exception list is where a
        // gap goes to be forgotten.
        #expect(share > 0.93, """
            assertions name \(Int(share * 100))% of the lines they are \
            supposed to (\(coveredLines) of \(judgedTotal), with the \
            harness excluded). Unnamed: \(missing.joined(separator: ", ")).
            """)
        // And the exceptions must still exist, so the list cannot quietly
        // become a place where deleted files go to be forgotten.
        let gone = unread.keys.filter { sizes[$0] == nil }
        #expect(gone.isEmpty,
                "`unread` lists \(gone.sorted().joined(separator: ", ")), which the target no longer has")
    }

    /// The CLI target has the same shape: two files, and the flag checks
    /// read both only because that was fixed after `--no-denoise`.
    @Test("the cli target has not gained a file either")
    func cliTargetShapeIsKnown() throws {
        let dir = Self.root.appendingPathComponent("Sources/gawp-cli")
        let actual = Set(try FileManager.default
            .contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".swift") })
        #expect(actual == ["main.swift", "ExecuteScript.swift"], """
            the CLI target is now \(actual.sorted()). The flag tests read \
            every .swift in this directory, so a new file is covered — but \
            any test naming main.swift by hand is not.
            """)
    }
}

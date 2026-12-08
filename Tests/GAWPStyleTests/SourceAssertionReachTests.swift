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
    ]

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

        let covered = sizes.filter {
            allTests.contains("Sources/GAWPApp/\($0.key)")
        }
        let asserted = covered.values.reduce(0, +)
        let share = Double(asserted) / Double(max(total, 1))
        let named = covered.keys.sorted().joined(separator: ", ")
        #expect(share > 0.8, """
            the assertions name \(named), which is \(Int(share * 100))% of \
            the target (\(asserted) of \(total) lines). The rest is asserted \
            by nothing that reads it by name.
            """)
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

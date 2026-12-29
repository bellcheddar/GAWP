// MarginStateTests.swift — INTERFACE.md item 10, options E and D.
import Testing
import Foundation
import GAWPGrammar
import GAWPData
@testable import GAWPStyle

@Suite("the state header, derived from the scene")
struct MarginStateTests {

    static func scene(_ lines: [String]) -> SceneState {
        var s = SceneState()
        for l in lines {
            guard let st = try? Canon.parse(l) else { continue }
            _ = s.apply(st)
        }
        return s
    }

    /// **IT ANSWERS THE QUESTION THE HISTORY CANNOT.** On a long script,
    /// "what is colouring chain B right now?" means reading every line,
    /// because nothing marks a line superseded four statements later.
    @Test("the last colour on a subject is the one reported")
    func lastColourWins() {
        let s = Self.scene([
            "colour chain B in orange",
            "colour chain A in teal",
            "colour chain B by B-factor",
        ])
        let rows = MarginState.rows(of: s)
        let colour = rows.first { $0.label == "colour" }
        let d = colour?.detail ?? ""
        #expect(d.contains("chain B by B-factor"),
                "the header does not report the colour in force: \(d)")
        #expect(!d.contains("chain B in orange"),
                "the header reports a superseded colour: \(d)")
        #expect(d.contains("chain A in teal"),
                "the header lost an unrelated subject: \(d)")
    }

    /// Hidden things are not reported as shown. A header that listed a
    /// hidden chain under `shown` would be worse than no header.
    @Test("a hidden subject is not reported as shown")
    func hiddenIsNotShown() {
        let s = Self.scene([
            "show the protein as cartoon",
            "show water as spheres",
            "hide water",
        ])
        let rows = MarginState.rows(of: s)
        let shown = rows.first { $0.label == "shown" }?.detail ?? ""
        #expect(shown.contains("the protein"))
        #expect(!shown.contains("water"),
                "water is hidden and still listed as shown: \(shown)")
        #expect(rows.contains { $0.label == "hidden" && $0.detail.contains("water") },
                "water is hidden and not reported as hidden")
    }

    /// **AN EMPTY HEADER IS ABSENT.** A box containing the word "none" is
    /// furniture claiming to be information.
    @Test("a scene with nothing in force has no rows")
    func emptySceneNoRows() {
        #expect(MarginState.rows(of: SceneState()).isEmpty)
    }

    /// The order is stable, so the header does not reshuffle between draws
    /// for no reason a reader can see.
    @Test("the same scene gives the same rows")
    func stableOrder() {
        let lines = ["colour chain E in orange", "colour chain A in teal",
                     "colour chain B by rainbow", "show the protein as cartoon"]
        let a = MarginState.rows(of: Self.scene(lines))
        let b = MarginState.rows(of: Self.scene(lines))
        #expect(a == b, "the header reordered itself between identical draws")
    }
}

@Suite("the subject filter, and what it must admit about itself")
struct MarginFilterTests {

    /// Chips come from what the script talks about, in first-mention
    /// order, so they do not reshuffle as a session grows.
    @Test("subjects are the ones the script mentions, in order")
    func subjectsInOrder() {
        let subs = MarginState.subjects(in: [
            "show the protein as cartoon",
            "colour chain B in orange",
            "hide water",
            "colour chain B by B-factor",
        ])
        #expect(subs.first == "the protein", "subjects: \(subs)")
        #expect(subs.contains("chain B"))
        #expect(subs.contains("water"))
        #expect(subs.filter { $0 == "chain B" }.count == 1,
                "a subject was listed twice: \(subs)")
    }

    /// **A CHIP CATCHES WHAT IT ASKS ABOUT.** `chain B` must match
    /// `residues 10 to 20 of chain B` as well, or the filter answers a
    /// narrower question than the chip's label.
    @Test("a chip matches a residue range within its chain")
    func chipCatchesRanges() {
        #expect(MarginState.line("colour residues 10 to 20 of chain B in orange",
                                 mentions: "chain B"))
        #expect(!MarginState.line("colour chain A in teal", mentions: "chain B"))
    }

    /// **THE COUNT IS NOT DECORATION.** A filtered history reads exactly
    /// like a complete one, and that is how somebody concludes a figure
    /// was built differently from how it was. Marc chose this option
    /// knowing the risk; the note is what stops it being a lie by
    /// omission, so it states both numbers and the subject.
    @Test("a filtered margin says what it is hiding")
    func filterSaysSo() {
        let note = MarginState.filterNote(showing: 3, of: 301,
                                          subject: "chain B")
        #expect(note.contains("3"))
        #expect(note.contains("301"))
        #expect(note.contains("chain B"))
        #expect(note.lowercased().contains("filtered"),
                "the note does not say a filter is on: \(note)")
    }
}

@Suite("the margin is wired to the state and the filter")
struct MarginStateWiringTests {

    /// **DERIVED ON EVERY DRAW, NEVER STORED.** The one hard rule of
    /// option E. A stored summary is a second copy of the truth and will
    /// disagree with the scene the first time something changes without
    /// going through it — the same defect as a view that quietly
    /// disagrees with the parser.
    @Test("the header is computed from the scene at the call site")
    func headerIsDerived() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // `shownScene` is `scene.scene` plus a snapshot fallback; the claim
        // is that the header is DERIVED at the call site rather than stored.
        // **THE CALL, NOT ITS ARGUMENT LIST.** This matched
        // `rows(of: shownScene)` closed-paren and all, so adding the
        // structure the schemes are checked against broke a test about
        // whether the header is stored. The claim is that it is derived
        // HERE; what else the call needs is the call's business.
        #expect(app.contains("state: MarginState.rows(of: shownScene"),
                "the state header is not derived from the scene")
        // And nothing holds it between draws.
        #expect(!app.contains("@State private var marginState"),
                "the state header is being stored")
    }

    /// **A FILTERED MARGIN KEEPS EACH LINE'S OWN NUMBER AND SAYS SO.**
    ///
    /// Renumbering the visible lines 1, 2, 3 would make a filtered margin
    /// indistinguishable from a three-statement script. Marc chose this
    /// option having been shown that risk; the note and the numbering are
    /// what stop it being a lie by omission.
    @Test("the filter keeps real line numbers and declares itself")
    func filterIsHonest() throws {
        let view = try AppSurfaceTests.code(at: "Sources/GAWPApp/MarginView.swift")
        #expect(view.contains("ForEach(visibleLines, id: \\.offset)"),
                "the filtered lines are no longer drawn from their own indices")
        #expect(view.contains("MarginState.filterNote(showing: visibleLines.count,"),
                "a filtered margin no longer says what it is hiding")
        // The note must be in the line list, not tucked in a corner.
        guard let r = view.range(of: "private var lineViews: some View {") else {
            Issue.record("the margin's line list is gone")
            return
        }
        let body = String(view[r.upperBound...].prefix(200))
        #expect(body.contains("filterNote"),
                "the filter note is not shown with the lines it describes")
    }

    /// Chips are controls, so they have no business in an exported FIGURE
    /// — the rule the search field and the selection popover follow.
    ///
    /// **BUT A STORE SHOT IS NOT A FIGURE — 2026-12-29.** It is a picture
    /// of the application, and an application with no chips, no panels and
    /// no ask box in it is not the one being sold. The furniture rule now
    /// has two readings, and `drawsFurniture` is where they are told apart:
    /// `!snapshot || storeShot`. An exported figure is still a figure.
    @Test("the chips are absent from a snapshot")
    func chipsAreChrome() throws {
        let view = try AppSurfaceTests.code(at: "Sources/GAWPApp/MarginView.swift")
        #expect(view.contains("if !subjects.isEmpty, drawsFurniture {"),
                "the filter chips would appear in an exported figure")
        // The reading that must not drift: furniture is suppressed in a
        // snapshot UNLESS this is a store shot. If `drawsFurniture` ever
        // stops naming both halves, every figure GAWP exports starts
        // carrying the app's controls baked into it.
        #expect(view.contains("!snapshot || storeShot"), """
            `drawsFurniture` no longer suppresses furniture in an exported \
            figure, so chips and panels will be drawn into one
            """)
    }
}

/// **THE ONLY PLACE THE APP SAYS A COLOURING DID NOT TAKE — 2026-12-25.**
///
/// `MarginState` appends `· not drawn` to a colour row when
/// `ColourScheme.indices(for:in:)` cannot produce indices, which is the
/// app's whole answer to "I asked for that colouring and the figure did
/// not change". Nothing else says it.
///
/// **IT HAD NO TEST.** Found while planning the right-margin accordion
/// Marc chose on 2026-12-25: collapsing the in-force box into a header
/// would have taken this warning off the screen and NOTHING WOULD HAVE
/// FAILED. The guard goes in before the box can be collapsed, so the
/// collapsed summary has to carry it.
@Suite("a colouring that did not take says so")
struct NotDrawnWarningTests {
    /// A structure with no B-factors at all, so colouring by them cannot
    /// produce indices and the figure does not change.
    static func structure() throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1atp.cif"))
    }

    @Test("a colouring the figure cannot draw is marked, not reported as done")
    func unrenderableColouringIsMarked() throws {
        let s = try Self.structure()
        // **NOT pLDDT.** That reads the B-factor COLUMN, which 1ATP has,
        // so it draws something -- meaningless, but drawn. RMSF needs
        // several models and 1ATP is single-model X-ray, so
        // `RMSF.perResidue` returns nil and the figure cannot change.
        let scene = MarginStateTests.scene(["colour the protein by RMSF"])
        let rows = MarginState.rows(of: scene, in: s)
        let colour = rows.first { $0.label == "colour" }
        let detail = colour?.detail ?? "(no colour row at all)"
        #expect(detail.contains("not drawn"),
                "the margin says `\(detail)` for a colouring 1ATP cannot draw; a reader is told it worked")
    }

    /// **THE POSITIVE CONTROL.** A metric blind to its own case would
    /// mark everything, which is no more useful than marking nothing.
    @Test("a colouring that does draw is not marked")
    func renderableColouringIsNotMarked() throws {
        let s = try Self.structure()
        let scene = MarginStateTests.scene(["colour the protein by B-factor"])
        let rows = MarginState.rows(of: scene, in: s)
        let colour = rows.first { $0.label == "colour" }
        let detail = colour?.detail ?? ""
        #expect(!detail.contains("not drawn"),
                "1ATP has B-factors and the margin still says `\(detail)`")
    }
}

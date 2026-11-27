// OverlayLineViewTests.swift — the verbs, once they left the popover.
import Testing
import Foundation
@testable import GAWPStyle
import GAWPGrammar

/// **THESE CLAIMS OUTLIVED THE VIEW THEY WERE WRITTEN FOR.**
///
/// They were `SelectionPopoverTests`. The popover is gone — Marc's ruling of
/// 2026-11-25, on Fable's recommendation, which reverses Fable's own of five
/// days earlier — and its verbs moved onto the one line above the command
/// bar. Everything the popover had to be true about, the line has to be true
/// about too: every item writes a sentence, nothing reaches the scene, the
/// styles come from one catalogue, and every statement it can write parses.
///
/// Renamed rather than deleted, because deleting a test with the view it
/// covered is how a property quietly stops being guaranteed.
@Suite("the line's verbs write sentences and nothing else")
struct OverlayLineViewTests {

    static func view() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/OverlayLineView.swift")
    }
    static func app() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    /// §1 allows exactly one route to the scene. Every control on the line
    /// puts a line on `onStatement`, the same channel the menu bar, the
    /// context menu and the command bar use.
    @Test("every item submits a statement and nothing touches the scene")
    func writesSentences() throws {
        let src = try Self.view()
        for verb in ["show ", "colour ", "hide ", "look at "] {
            #expect(src.contains("onStatement(\"\(verb)"),
                    "no item writes `\(verb)…`")
        }
        #expect(!src.contains("scene."),
                "the line reaches into the scene")
        #expect(!src.contains("SceneRenderer"),
                "the line reaches into the renderer")
    }

    /// One catalogue, as the context menu and the deleted popover both used.
    /// A second hand-typed copy is how this project has advertised things it
    /// could not do, more than once.
    @Test("the styles and ramps come from the catalogue")
    func fromTheCatalogue() throws {
        let src = try Self.view()
        #expect(src.contains("MenuCatalogue.styles"),
                "the styles are a second copy")
        #expect(src.contains("MenuCatalogue.ramps"),
                "the ramps are a second copy")
        #expect(!src.contains("\"cartoon\""),
                "a style name is typed out in the view")
    }

    /// Every sentence the line can write must parse, or a click produces a
    /// refusal rather than a figure.
    @Test("every statement the line can write parses")
    func everyStatementParses() throws {
        let subject = "the protein"
        var lines: [String] = ["hide \(subject)", "look at \(subject)"]
        for style in MenuCatalogue.styles {
            lines.append("show \(subject) as \(style)")
        }
        for ramp in MenuCatalogue.ramps {
            lines.append("colour \(subject) \(ramp)")
        }
        for c in ContextBar.offeredContours {
            lines.append(String(format: "show the map at %.1f sigma", c))
        }
        for line in lines {
            #expect((try? Canon.parse(line)) != nil, "`\(line)` does not parse")
        }
    }

    /// **THE LINE IS PART OF THE CAPSULE, NOT A FIFTEENTH PANEL.**
    ///
    /// The complaint that started this was that there were too many
    /// surfaces. A readout that floated on its own glass would have been
    /// the answer to a different question.
    @Test("the line shares the command capsule's glass")
    func oneShape() throws {
        let app = try Self.app()
        // **STATED AS A RELATION, NOT AS A WINDOW.** Two earlier versions
        // of this measured the formatting: one read a fixed 1400 characters
        // after the line's construction, which the tray then pushed the
        // capsule's surface past, and one tried to bound the enclosing
        // block by its next doc comment, which ran 34,000 characters.
        //
        // The claim is a relation between three things, so it is asserted
        // as one: the echo, the line and the input appear in that order,
        // and NO glass surface appears between them. One rim around the
        // cluster is the point, and Fable's rule is that glass is never
        // stacked on glass.
        guard let echo = app.range(of: "EchoView(echo: pending"),
              let line = app.range(of: "OverlayLineView("),
              let bar = app.range(of: "CommandBar(utterance:") else {
            Issue.record("the capsule's three parts are not all there")
            return
        }
        #expect(echo.lowerBound < line.lowerBound,
                "the tray is below the line; §6 says it expands upward")
        #expect(line.lowerBound < bar.lowerBound,
                "the line is below the input it belongs to")
        let between = String(app[echo.lowerBound..<bar.lowerBound])
        let glasses = between.components(separatedBy: ".glassSurface(").count - 1
        #expect(glasses == 0,
                "\(glasses) glass surface(s) sit between the tray and the input; one rim around the cluster was the point")
    }

    /// Focus mode clears everything but the molecule, and the line is
    /// chrome. §2 is explicit that it is.
    @Test("focus mode hides the line")
    func focusHidesIt() throws {
        let app = try Self.app()
        #expect(app.contains("if let line = overlayLine, !focusMode {"),
                "the line survives focus mode")
    }
}

/// **THE POINTER LEVEL, wired from the surfaces that already tracked one.**
///
/// Marc chose on 2026-11-25 that pointing beats the selection. Step 5 is
/// where that choice became visible, and the wiring turned out to be
/// shorter than expected: the sequence ribbon has emitted `.hover(span)`
/// since the track rows were built, and its only consumer discarded it on
/// the first line.
@Suite("pointing names what is under the pointer")
struct PointerLevelTests {

    static func app() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    /// **THE HOVER WAS BEING THROWN AWAY.** `RibbonGesture.mutatesState`
    /// exists precisely to tell a hover from a click, and the handler used
    /// it to ignore one of the two — `guard gesture.mutatesState else {
    /// return }` on its first line, for as long as the rows have existed.
    @Test("the ribbon's hover reaches the line instead of being discarded")
    func ribbonHoverIsUsed() throws {
        let src = try Self.app()
        #expect(src.contains("if case .hover(let span) = gesture {"),
                "the ribbon's hover is discarded again")
        guard let g = src.range(of: "private func handleRibbon"),
              let h = src.range(of: "if case .hover(let span) = gesture {"),
              let m = src.range(of: "guard gesture.mutatesState else") else {
            Issue.record("the ribbon handler has changed shape")
            return
        }
        #expect(g.lowerBound < h.lowerBound && h.lowerBound < m.lowerBound,
                "the hover is handled after the guard that discards it, so it is still thrown away")
    }

    /// Pointing at a residue that carries a site names the SITE. `CYS 6`
    /// is true and `disulphide 6–127` is what the reader wanted to know.
    @Test("a site wins the label, and the residue is still said")
    func siteWinsTheLabel() {
        let plain = RibbonColumn(
            column: 0, residueIndex: 5, oneLetter: "C", secondary: "E",
            isObserved: true, authorNumber: 6)
        let p1 = plain.pointed(inChain: "A")
        #expect(p1.label == "C6 of chain A")
        #expect(p1.evidence?.contains("strand") == true)

        let marked = RibbonColumn(
            column: 0, residueIndex: 5, oneLetter: "C", secondary: "E",
            isObserved: true, authorNumber: 6,
            site: "S", siteLabel: "disulphide 6–127")
        let p2 = marked.pointed(inChain: "A")
        #expect(p2.label == "disulphide 6–127",
                "the site did not win the label")
        #expect(p2.evidence == "C6 of chain A",
                "the residue is no longer said at all")
    }

    /// An unmodelled residue says so. It is the caveat the whole panel
    /// exists to make visible, and the pointer is where someone asks.
    @Test("an unmodelled residue says so under the pointer")
    func unmodelledSaysSo() {
        let gap = RibbonColumn(
            column: 0, residueIndex: 9, oneLetter: "G", secondary: nil,
            isObserved: false, authorNumber: 10)
        #expect(gap.pointed(inChain: "B").evidence?
            .contains("not modelled") == true)
    }

    /// **AND THE MARGIN'S SITES LIST IS GONE**, because `Sites ▾` on the
    /// line carries the same rows writing the same statements. It sat at
    /// the TOP of a scroll view that auto-scrolls to the newest line, so
    /// in practice it was above the fold the moment a script had a few
    /// statements in it.
    @Test("the margin is purely the script again")
    func marginIsTheScript() throws {
        let margin = try AppSurfaceTests.code(
            at: "Sources/GAWPApp/MarginView.swift")
        #expect(!margin.contains("private var annotationSection"),
                "the margin lists the sites again, which the line already does")
        // And the rows did not simply vanish: the line offers them.
        let view = try AppSurfaceTests.code(
            at: "Sources/GAWPApp/OverlayLineView.swift")
        // THROUGH THE SNAPSHOT-AWARE HELPER, lower-case `menu(`: a real
        // `Menu` here would rasterise as a yellow placeholder in every
        // store screenshot, which is the defect `StoreShotTests` caught on
        // the line on 2026-11-26. Asserting the helper rather than `Menu(`
        // pins the rows AND the way they are drawn.
        #expect(view.contains("menu(\"Sites ("),
                "nothing offers the derived sites any more")
        #expect(view.contains("onStatement(s.statement)"),
                "the sites menu does not write the statements the margin's rows wrote")
    }
}

/// **THE VIEWPORT'S OWN POINTER**, step 6 and the only part of the
/// consolidation that is new plumbing rather than rewiring.
///
/// Hover existed on the sequence rows and on margin lines. The molecule —
/// the thing people spend the day pointing at — had none, so Marc's ruling
/// that pointing beats the selection was true everywhere except the surface
/// it matters most on.
@Suite("the molecule answers the pointer")
struct ViewportPointerTests {

    static func app() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }
    static func host() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPRender/MetalLayerHost.swift")
    }

    /// **A DWELL, NOT EVERY MOVE.** Each report costs a pick, and a pick
    /// reads the frame's ID buffer. Crossing a molecule at speed would fire
    /// one per frame and flicker the line through twenty residues nobody
    /// asked about.
    @Test("the pointer reports on rest, not on every movement")
    func dwells() throws {
        let src = try Self.host()
        #expect(src.contains("func mouseMoved(with event: NSEvent)"),
                "the viewport does not track the pointer")
        #expect(src.contains("withTimeInterval: 0.15"),
                "there is no dwell, so the line flickers through every residue the pointer crosses")
        #expect(src.contains("dwell?.invalidate()"),
                "a pending dwell is never cancelled, so a report arrives after the pointer has moved on")
    }

    /// Leaving reports nil, which is what gives the selection back. Marc's
    /// ruling is only safe because the pointer level is COVERED, never
    /// cancelling: a hover that did not clear itself would leave the line
    /// naming something the reader has stopped pointing at.
    @Test("leaving the viewport gives the line back")
    func leavingClears() throws {
        let src = try Self.host()
        #expect(src.contains("func mouseExited(with event: NSEvent)"),
                "nothing notices the pointer leaving")
        guard let r = src.range(of: "func mouseExited(with event: NSEvent)") else {
            return
        }
        let body = String(src[r.upperBound...].prefix(400))
        #expect(body.contains("onPointerRest(nil)"),
                "leaving does not clear the pointer, so the line names what is no longer under it")
    }

    /// A drag cancels a pending dwell. A drag is not a question about what
    /// is under the pointer, and reporting one mid-orbit would name
    /// whatever the molecule happened to be showing.
    @Test("orbiting does not ask what is under the pointer")
    func dragCancels() throws {
        let src = try Self.host()
        guard let r = src.range(of: "func mouseDragged(with event: NSEvent)") else {
            Issue.record("a drag no longer cancels the dwell")
            return
        }
        let body = String(src[r.upperBound...].prefix(300))
        #expect(body.contains("dwell?.invalidate()"),
                "a dwell survives a drag, so an orbit names a residue")
    }

    /// **THE SAME PICK THE CLICK USES**, so pointing at an atom and
    /// clicking it cannot disagree about which residue it is — and the
    /// same sentence the sequence row uses, so the two surfaces one above
    /// the other name a residue identically.
    @Test("the pointer and the click resolve the same way")
    func sharesThePick() throws {
        let src = try Self.app()
        guard let r = src.range(of: "onPointerRest: { at in") else {
            Issue.record("the viewport's pointer is not wired")
            return
        }
        // **1,600 CHARACTERS, NOT 900.** The window has to reach the end of
        // the closure or the check asserts about how far down the file a
        // line sits. It was 900 and the hover diagnostics added on
        // 2026-11-27 — the pixel the dwell was given, and which clause of
        // the guard refused — pushed `pointed` past it, so a guard about
        // what the pointer DOES failed over the length of a comment.
        let body = String(src[r.upperBound...].prefix(1600))
        #expect(body.contains("engine.renderer.pickLive("),
                "the pointer has its own picking, which can disagree with the click's")
        #expect(body.contains("Self.pointed(at: r, in: s)"),
                "the viewport writes its own sentence rather than the one the sequence row uses")
    }
}

import Testing
import Foundation
import GAWPGrammar
import GAWPData
import GAWPStyle
@testable import GAWPRender

private func load(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
}

private func scene(_ name: String = "1ubq.cif") throws -> Scene {
    let s = try load(name)
    return Scene(structure: s, secondary: DSSP.assign(s))
}

@Suite("Scene")
struct SceneTests {

    @Test("nothing is drawn until a show says so")
    func hiddenByDefault() throws {
        let sc = try scene()
        #expect(sc.resolved().visibleCount == 0)
        #expect(sc.layers.isEmpty)
    }

    @Test("show assigns a style and a colour")
    func basicShow() throws {
        var sc = try scene()
        try sc.apply(script: "show the protein as cartoon in deep blue")
        let r = sc.resolved()
        #expect(r.visibleCount == 602)                  // 1UBQ's protein atoms
        #expect(!r.atomsVisible(as: .cartoon).isEmpty)
        let blue = Palette.colour(hue: "blue", step: .deep)!
        let first = r.atomsVisible(as: .cartoon)[0]
        #expect(r.colour[first] == blue)
        // Waters were not shown, so they stay hidden.
        #expect(r.visibleCount < sc.structure.atomCount)
    }

    /// The painter's model, which is how every script in the field already
    /// reads: a later layer paints over an earlier one, so statement order is
    /// meaningful in exactly the way users expect.
    @Test("a later layer paints over an earlier one")
    func painterOrder() throws {
        var sc = try scene("2rh1.cif")
        try sc.apply(script: """
        show the protein as cartoon in grey 80%
        show atoms in chain B as spheres in red
        """)
        let r = sc.resolved()
        #expect(!r.atomsVisible(as: .cartoon).isEmpty)
        #expect(!r.atomsVisible(as: .spheres).isEmpty)
        // Chain B is spheres; nothing of chain B is still cartoon.
        let s = sc.structure
        for a in r.atomsVisible(as: .spheres) {
            #expect(s.chains[s.residue(ofAtom: a).chainIndex].authAsymID == "B")
        }
        for a in r.atomsVisible(as: .cartoon) {
            #expect(s.chains[s.residue(ofAtom: a).chainIndex].authAsymID != "B")
        }
    }

    @Test("hide paints over a show, and a later show paints over the hide")
    func hideAndReshow() throws {
        var sc = try scene()
        try sc.apply(script: "show atoms as spheres in red")
        #expect(sc.resolved().visibleCount == sc.structure.atomCount)

        try sc.apply(script: "hide water")
        let afterHide = sc.resolved()
        #expect(afterHide.visibleCount == 602)
        // Every water is gone.
        let s = sc.structure
        for a in 0..<s.atomCount where s.residue(ofAtom: a).compID == "HOH" {
            #expect(afterHide.style[a] == nil)
        }

        try sc.apply(script: "show water as spheres in cyan")
        #expect(sc.resolved().visibleCount == sc.structure.atomCount)
    }

    /// `colour` changes colour only. Carrying the style forward is the whole
    /// difference between recolouring and redrawing.
    @Test("colour keeps the existing style")
    func recolourKeepsStyle() throws {
        var sc = try scene()
        try sc.apply(script: "show the protein as spheres in grey 80%")
        try sc.apply(script: "colour the protein in red")
        let r = sc.resolved()
        // Still spheres, now red.
        #expect(r.atomsVisible(as: .spheres).count == 602)
        #expect(r.atomsVisible(as: .cartoon).isEmpty)
        #expect(r.colour[r.atomsVisible(as: .spheres)[0]]
                == Palette.colour(hue: "red")!)
    }

    @Test("colouring something hidden does not reveal it")
    func recolourDoesNotReveal() throws {
        var sc = try scene()
        try sc.apply(script: "show the protein as cartoon in grey 80%")
        try sc.apply(script: "colour water in red")
        let r = sc.resolved()
        // Water was never shown; colouring it must not draw it.
        let s = sc.structure
        for a in 0..<s.atomCount where s.residue(ofAtom: a).compID == "HOH" {
            #expect(r.style[a] == nil)
        }
        #expect(r.visibleCount == 602)
    }

    @Test("colour by a property uses the ramp and records it for the legend")
    func colourByProperty() throws {
        var sc = try scene()
        try sc.apply(script: "show the protein as cartoon")
        try sc.apply(script: "colour the protein by B-factor")
        let r = sc.resolved()
        // STYLE.md §4 rule ②: a property-coloured figure must carry a scale.
        #expect(r.rampsInUse == ["B-factor"])
        // Atoms with different B-factors get different colours.
        let s = sc.structure
        let visible = r.atomsVisible(as: .cartoon)
        let lo = visible.min { s.atoms.bFactor[$0] < s.atoms.bFactor[$1] }!
        let hi = visible.max { s.atoms.bFactor[$0] < s.atoms.bFactor[$1] }!
        #expect(r.colour[lo] != r.colour[hi])
    }

    /// Rule ③: two structures each auto-scaled to their own range are not
    /// comparable, and they get compared constantly.
    @Test("an explicit range freezes the ramp domain")
    func frozenRange() throws {
        var a = try scene()
        var b = try scene()
        try a.apply(script: "colour the protein by B-factor")
        try b.apply(script: "colour the protein by B-factor from 0 to 50")
        // Both must show a ramp…
        #expect(a.layers.last?.appearance.ramp != nil)
        let rb = try #require(b.layers.last?.appearance.ramp)
        // …but the explicit one carries the stated domain.
        #expect(rb.domain?.min == 0)
        #expect(rb.domain?.max == 50)
        #expect(rb.frozenRange.contains("0–50"))
    }

    @Test("a material can ride along with the colour")
    func material() throws {
        var sc = try scene()
        try sc.apply(script: "show the protein as cartoon in waxy deep blue")
        let layer = try #require(sc.layers.last)
        #expect(layer.appearance.material == .waxy)
        #expect(layer.appearance.colour == Palette.colour(hue: "blue", step: .deep))
        #expect(sc.resolved().material[0] == .waxy)
    }

    @Test("transparency reaches the resolved atoms")
    func transparency() throws {
        var sc = try scene()
        try sc.apply(script: "show the protein as surface in grey 80%, 60% transparent")
        let r = sc.resolved()
        let a = r.atomsVisible(as: .surface).first!
        #expect(abs(r.transparency[a] - 0.6) < 1e-5)
    }

    @Test("legacy style names canonicalise on the way in")
    func legacyStyles() throws {
        var sc = try scene()
        try sc.apply(script: "show the protein as putty in red")
        #expect(sc.layers.last?.appearance.style == .worm)
        // And the recorded source is the canonical form, not what was typed.
        #expect(sc.script.contains("worm"))
        #expect(!sc.script.contains("putty"))
    }

    @Test("secondary-structure nouns work in a scene")
    func secondaryStructureNouns() throws {
        var sc = try scene()
        try sc.apply(script: """
        show the protein as cartoon in grey 80%
        show helices as cartoon in red
        show sheets as cartoon in blue
        """)
        let r = sc.resolved()
        let red = Palette.colour(hue: "red")!
        let blue = Palette.colour(hue: "blue")!
        #expect(r.colour.contains(red))
        #expect(r.colour.contains(blue))
        // No atom is both.
        let redAtoms = Set((0..<r.colour.count).filter { r.colour[$0] == red })
        let blueAtoms = Set((0..<r.colour.count).filter { r.colour[$0] == blue })
        #expect(redAtoms.isDisjoint(with: blueAtoms))
        #expect(!redAtoms.isEmpty && !blueAtoms.isEmpty)
    }

    /// `GRAMMAR.md` §7 bans hidden state, so a scene must be reconstructible
    /// from its statements. That is what makes a `.gawp` file authoritative
    /// rather than a hint.
    @Test("a scene replays from its own script to the same pixels")
    func replayEquivalence() throws {
        let source = """
        show the protein as cartoon in grey 80%
        show helices as cartoon in deep blue
        hide water
        colour the protein by B-factor from 0 to 60
        """
        var a = try scene()
        try a.apply(script: source)

        var b = try scene()
        try b.apply(script: a.script)

        let ra = a.resolved(), rb = b.resolved()
        #expect(ra.style == rb.style)
        #expect(ra.colour == rb.colour)
        #expect(ra.transparency == rb.transparency)
        #expect(ra.rampName == rb.rampName)
        #expect(a.script == b.script)
    }

    /// **THE REFUSAL MOVED EARLIER ON 2026-12-18, AND THAT IS THE POINT.**
    ///
    /// `colour the protein by ipTM` used to reach `Scene.apply` and throw
    /// `SceneError.unknownRamp`. It is now refused at PARSE, by
    /// `Canon.parse`, because a `by` that will decide a colour has to name
    /// a colouring — and ipTM left the colouring list the same afternoon
    /// under Marc's `props: build-four-drop-two` ruling, while staying
    /// sayable as a ranking.
    ///
    /// Earlier is better for two reasons worth writing down: the sentence
    /// never enters the script, so a figure cannot be built carrying a line
    /// that does nothing; and `Canon.parse` is the one place every path
    /// shares, so the app, the CLI and an opened `.gawp` file all get the
    /// same answer, which is what the three-consumers comment in that file
    /// is about.
    @Test("an unknown style or an unconventional property is refused clearly")
    func errors() throws {
        var sc = try scene()
        // A property with no convention prompts a choice rather than a guess.
        let err = #expect(throws: (any Error).self) {
            try sc.apply(script: "colour the protein by ipTM")
        }
        // The message still has to NAME the answers, wherever it is thrown
        // from. That is the property this test was always about, and it is
        // the rule `unknownRamp` itself was fixed to follow the same day
        // after offering six of thirteen.
        #expect("\(err!)".contains("pLDDT") == true)
        #expect("\(err!)".contains("ipTM") == true,
                "the refusal does not quote what was asked for")
        // Verbs that do not change the display are ignored, not rejected, so a
        // whole script can be replayed without filtering.
        #expect(try sc.apply(Canon.parse("look at the ligand")) == false)
        #expect(try sc.apply(Canon.parse("show the protein as cartoon")) == true)
    }
}

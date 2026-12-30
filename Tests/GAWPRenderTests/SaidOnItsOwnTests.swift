// SaidOnItsOwnTests.swift — what a script says on a line of its own reaches
// the geometry, and is not merely recorded.
import Testing
import Foundation
import Metal
@testable import GAWPRender
import GAWPData
import GAWPGrammar
import GAWPStyle

/// **THREE THINGS THE REPORT SAID AND THE FIGURE DID NOT, 2026-12-30.**
///
/// All three were found the day the coverage harness first asked a
/// statement about the figure for a changed figure, having until then asked
/// only whether `atoms` resolved — which it always does.
///
/// - A base option on its own line — `show the nucleic acid with base
///   blocks` — was reported "applied" and moved 0.0000% of the figure,
///   against 3.4447% as a clause of the style statement.
/// - A stick radius had no sentence at all.
/// - Two lighting rigs in one script drew whichever Swift's per-process
///   hash seed put first (`SceneWithoutTests.oneLightingRig`).
@Suite("a clause said on its own line reaches the geometry")
struct SaidOnItsOwnTests {

    static func build(_ fixture: String, _ lines: [String])
        throws -> (state: SceneGPUState, notes: [String])? {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/\(fixture).cif")
        let s = try MMCIFReader().read(contentsOf: url)
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        var notes: [String] = []
        let state = try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .mesh,
            notify: { notes.append($0) })
        return (state, notes)
    }

    /// The radius each atom is drawn at, by element symbol, for the atoms
    /// of one residue name — read back from the buffer the GPU is given.
    static func radii(_ fixture: String, _ lines: [String], of comp: String)
        throws -> (radii: [Float], vdw: [Float], bonds: Int)? {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/\(fixture).cif")
        let s = try MMCIFReader().read(contentsOf: url)
        var scene = SceneState()
        // What a figure opens with, because the defect was a statement
        // losing to the opening default.
        for l in ["show the small molecules as sticks",
                  "show the metals as spheres"] + lines {
            _ = scene.apply(try Canon.parse(l))
        }
        let state = try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .mesh,
            notify: { _ in })
        let pr = state.geometry.positionRadius.contents()
            .assumingMemoryBound(to: Float.self)
        var drawn: [Float] = [], full: [Float] = []
        for i in 0..<s.atoms.count {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, s.residues[r].compID == comp else { continue }
            drawn.append(pr[i * 4 + 3])
            full.append(Element.radius(z: s.atoms.elementZ[i]))
        }
        return (drawn, full, state.bonds?.bondCount ?? 0)
    }

    /// **`show the ligand as spheres` DREW STICKS.** The opening default
    /// is `show the small molecules as sticks`, a different key over the
    /// same atoms, and every key with a bond style was drawn whatever was
    /// said after it: 0.0000% of the figure changed while the report said
    /// "spheres the ligand — full van der Waals radii".
    @Test("a later style takes its atoms from the opening sticks",
          arguments: ["show the ligand as spheres", "show ATP as spheres"])
    func spheresReplaceTheOpeningSticks(_ line: String) throws {
        guard let after = try Self.radii("1atp", [line], of: "ATP"),
              let before = try Self.radii("1atp", [], of: "ATP")
        else { return }
        #expect(after.radii.count == 31)
        #expect(after.radii == after.vdw, "full van der Waals, as reported")
        #expect(after.bonds == 0, "\(after.bonds) bonds still drawn")
        // The control: unasked, they are sticks — a joint radius and bonds.
        #expect(before.radii.allSatisfy { abs($0 - 0.18) < 1e-5 })
        #expect(before.bonds == 33)
    }

    @Test("and saying sticks again takes them back")
    func theLastStyleSaidWins() throws {
        guard let back = try Self.radii("1atp", [
            "show the ligand as spheres", "show the ligand as sticks"],
            of: "ATP") else { return }
        #expect(back.radii.allSatisfy { abs($0 - 0.18) < 1e-5 })
        #expect(back.bonds == 33)
    }

    /// 0.18 Å beads on 0.12 Å bonds, under a report that said "0.28 of
    /// van der Waals, with bonds".
    @Test("a ball and stick has balls of 0.28 of the van der Waals radius")
    func ballAndStickHasBalls() throws {
        guard let b = try Self.radii("1atp", [
            "show the ligand as ball and stick"], of: "ATP") else { return }
        for (drawn, full) in zip(b.radii, b.vdw) {
            #expect(abs(drawn - full * 0.28) < 1e-5, "\(drawn) of \(full)")
        }
        #expect(b.bonds == 33)
        // And the script's own scale is the ball's.
        guard let asked = try Self.radii("1atp", [
            "show the ligand as ball and stick",
            "show atoms with sphere scale 0.4"], of: "ATP") else { return }
        for (drawn, full) in zip(asked.radii, asked.vdw) {
            #expect(abs(drawn - full * 0.4) < 1e-5, "\(drawn) of \(full)")
        }
    }

    /// The look every figure with a metal has opened with since
    /// 2026-12-14 — not changed by the ownership rule, though the opening
    /// `show the metals as spheres` is a later style over the same atoms.
    @Test("a lone ion under the opening sticks is still a ball",
          arguments: [[], ["show the ligand as spheres"],
                      ["show the ligand as ball and stick"]])
    func loneIonsStayBalls(_ lines: [String]) throws {
        guard let mn = try Self.radii("1atp", lines, of: "MN")
        else { return }
        #expect(mn.radii.count == 2)
        for (drawn, full) in zip(mn.radii, mn.vdw) {
            #expect(abs(drawn - full * 0.28) < 1e-5, "\(drawn) of \(full)")
        }
    }

    /// What the renderer was left drawing of one residue name, in a
    /// figure that opens the way every figure does: how many of its atoms
    /// the visibility mask keeps, the bonds, and each atom's palette slot.
    struct Drawn {
        var visible = 0
        var atoms = 0
        var bonds = 0
        var slots: [UInt8] = []
        var elements: [Int] = []
    }
    static let opening = ["show the protein as cartoon with shadows",
                          "colour the protein by chain",
                          "show the small molecules as sticks",
                          "show the metals as spheres", "hide the water"]

    static func drawn(_ lines: [String], of comp: String) throws -> Drawn {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        var scene = SceneState()
        for l in opening + lines { _ = scene.apply(try Canon.parse(l)) }
        let state = try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .mesh,
            notify: { _ in })
        let mask = state.geometry.visibility.contents()
            .assumingMemoryBound(to: UInt8.self)
        let slot = state.geometry.colourIndex.contents()
            .assumingMemoryBound(to: UInt8.self)
        var d = Drawn()
        d.bonds = state.bonds?.bondCount ?? 0
        for i in 0..<s.atoms.count {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, s.residues[r].compID == comp else { continue }
            d.atoms += 1
            if mask[i >> 3] & UInt8(1 << (i & 7)) != 0 { d.visible += 1 }
            d.slots.append(slot[i])
            d.elements.append(Int(s.atoms.elementZ[i]))
        }
        return d
    }

    /// **`hide the ligand` DREW THE LIGAND, in every figure with a
    /// cartoon, from 2026-11-19.** The renderer hands back the atoms an
    /// atomic style asked for after the cartoon has taken the polymer's
    /// away, and handed them back whatever `hide` had said since.
    @Test("a hide survives the cartoon", arguments: [
        "hide the ligand", "hide ATP", "hide the small molecules"])
    func aHideSurvivesTheCartoon(_ line: String) throws {
        let before = try Self.drawn([], of: "ATP")
        let after = try Self.drawn([line], of: "ATP")
        // The control: unhidden, all 31 atoms and their 33 bonds.
        #expect(before.visible == 31 && before.bonds == 33,
                "\(before.visible) atoms, \(before.bonds) bonds")
        #expect(after.visible == 0, "\(after.visible) of 31 still drawn")
        #expect(after.bonds == 0, "\(after.bonds) bonds still drawn")
    }

    @Test("and a show after the hide brings them back")
    func aShowAfterTheHide() throws {
        let back = try Self.drawn(["hide the ligand", "show the ligand"],
                                  of: "ATP")
        #expect(back.visible == 31 && back.bonds == 33,
                "\(back.visible) atoms, \(back.bonds) bonds")
    }

    /// A hide is replayed from the script, word for word, and the words
    /// were `it` and `the selection`.
    @Test("a hide by referent hides what the referent meant", arguments: [
        "hide it", "hide the selection", "hide them"])
    func aHideByReferent(_ line: String) throws {
        let after = try Self.drawn(["select the ligand", line], of: "ATP")
        #expect(after.visible == 0, "\(after.visible) of 31 still drawn")
    }

    @Test("and a referent at the end of a phrase is read too", arguments: [
        "hide atoms not in the selection", "hide atoms not in it"])
    func aReferentInsideAPhrase(_ line: String) throws {
        let script = ["select the ligand", line]
        #expect(try Self.drawn(script, of: "ATP").visible == 31)
        #expect(try Self.drawn(script, of: "MN").visible == 0)
    }

    /// "Carbons unchanged, the rest by element" took a metal ion's colour
    /// back every time: it has no carbons to carry one.
    @Test("a lone ion keeps the colour the script gave it")
    func aLoneIonKeepsItsColour() throws {
        let plain = try Self.drawn([], of: "MN")
        let black = try Self.drawn(["colour the metal in black"], of: "MN")
        #expect(plain.slots.count == 2 && black.slots.count == 2)
        #expect(black.slots[0] == black.slots[1])
        #expect(black.slots != plain.slots,
                "still slot \(plain.slots): the element default took it back")
        // And a heteroatom that is part of a molecule still goes by
        // element under a flat colour — that rule is not what changed.
        let atp = try Self.drawn([], of: "ATP")
        let painted = try Self.drawn(["colour ATP in black"], of: "ATP")
        for k in 0..<atp.slots.count {
            let carbon = atp.elements[k] == 6
            #expect((painted.slots[k] == atp.slots[k]) == !carbon,
                    "atom \(k), Z \(atp.elements[k])")
        }
    }

    /// PyMOL's `util.cbac` is translated to this sentence, which parsed,
    /// ran, reported nothing and changed nothing.
    @Test("a colour statement can carry a carbon colour")
    func carbonsOnAColourStatement() throws {
        let plain = try Self.drawn([], of: "ATP")
        let cyan = try Self.drawn(["colour ATP with cyan carbons"], of: "ATP")
        for k in 0..<plain.slots.count {
            let carbon = plain.elements[k] == 6
            #expect((cyan.slots[k] == plain.slots[k]) == !carbon,
                    "atom \(k), Z \(plain.elements[k])")
        }
    }

    /// The opening line's ions are the sticks' balls. The same atoms
    /// under any other words are the script asking for spheres.
    @Test("an ion the script asks for as spheres is a sphere", arguments: [
        "show the metal as spheres", "show atoms of element MN as spheres",
        "show atoms named MN as spheres"])
    func explicitIonSpheres(_ line: String) throws {
        let mn = try #require(try Self.radii("1atp", [line], of: "MN"))
        #expect(mn.radii == mn.vdw, "\(mn.radii) of \(mn.vdw)")
    }

    static let dna = "show the nucleic acid as cartoon"

    @Test("a base option on its own line is the option as a clause",
          arguments: [("base blocks", BaseStyle.blocks),
                      ("base ladder", .ladder)])
    func baseOptionAlone(_ words: String, _ wanted: BaseStyle)
        throws {
        guard let alone = try Self.build(
            "1bna", [Self.dna, "show the nucleic acid with \(words)"]),
              let clause = try Self.build(
            "1bna", ["show the nucleic acid as cartoon with \(words)"]),
              let plain = try Self.build("1bna", [Self.dna])
        else { return }
        #expect(alone.state.ribbonOptions.bases == wanted,
                "\(alone.state.ribbonOptions.bases)")
        #expect(alone.state.ribbonOptions == clause.state.ribbonOptions)
        // The control: the fixture does not open that way.
        #expect(plain.state.ribbonOptions.bases != wanted)
    }

    @Test("the last one said wins, and a style said again starts over")
    func lastWinsAndAStyleStartsOver() throws {
        guard let a = try Self.build("1bna", [
            Self.dna, "show the nucleic acid with base blocks",
            "show the nucleic acid with base ladder"]),
              let b = try Self.build("1bna", [
            Self.dna, "show the nucleic acid with base ladder",
            "show the nucleic acid with base blocks"]),
              let c = try Self.build("1bna", [
            Self.dna, "show the nucleic acid with base blocks", Self.dna])
        else { return }
        #expect(a.state.ribbonOptions.bases == .ladder)
        #expect(b.state.ribbonOptions.bases == .blocks)
        // "A base option must not outlive the statement that set the
        // style" — `CartoonOptionMenuTests` — and it still does not.
        #expect(c.state.ribbonOptions.bases == RibbonOptions().bases)
    }

    @Test("strand arrows come off on a line of their own")
    func arrowsAlone() throws {
        guard let off = try Self.build("1atp", [
            "show the protein as cartoon", "show the protein without arrows"]),
              let on = try Self.build("1atp", ["show the protein as cartoon"])
        else { return }
        #expect(!off.state.ribbonOptions.arrows)
        #expect(on.state.ribbonOptions.arrows)
    }

    @Test("a stick radius the script gives is the one reported and drawn")
    func stickRadiusIsReported() throws {
        let sticks = "show the ligand as sticks"
        guard let asked = try Self.build("1atp", [
            sticks, "show atoms with stick radius 0.3"]),
              let plain = try Self.build("1atp", [sticks])
        else { return }
        let said = asked.notes.filter { $0.contains("radius 0.3 Å") }
        #expect(!said.isEmpty, "\(asked.notes.filter { $0.hasPrefix("sticks") })")
        // No line of the report still names the radius it replaced.
        #expect(!asked.notes.contains { $0.contains("0.18 Å") },
                "\(asked.notes.filter { $0.contains("0.18") })")
        // And unasked, the style's own is what is reported.
        #expect(plain.notes.contains { $0.contains("0.18 Å") })
        #expect(!plain.notes.contains { $0.contains("as the script asks") })
    }

    @Test("a sphere scale is reported on spheres, and declined without any")
    func sphereScale() throws {
        guard let asked = try Self.build("1atp", [
            "show the ligand as spheres", "show atoms with sphere scale 0.5"]),
              let none = try Self.build("1atp", [
            "show the ligand as sticks", "show atoms with sphere scale 0.5"])
        else { return }
        #expect(asked.notes.contains {
            $0.contains("scale 0.5 of van der Waals, as the script asks") },
                "\(asked.notes.filter { $0.hasPrefix("spheres") })")
        #expect(!asked.notes.contains { $0.contains("full van der Waals") })
        // Sticks are not spheres, and the report says the scale did nothing.
        #expect(none.notes.contains {
            $0.contains("scale 0.5 NOT APPLIED") },
                "\(none.notes.filter { $0.hasPrefix("spheres") })")
    }
}

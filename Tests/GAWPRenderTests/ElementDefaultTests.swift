// ElementDefaultTests.swift — sticks are element-coloured unless told otherwise.
import Testing
import Foundation
import Metal
@testable import GAWPRender
import GAWPData
import GAWPGrammar
import GAWPStyle

/// **A STICK FIGURE READS BY ELEMENT: carbons keep the colour they have,
/// everything else takes CPK.**
///
/// Marc, 2026-12-02: *"stick colors should default to showing element colors
/// (C=current, N=blue, O=red)"*.
///
/// `STYLE.md` §4 has said this of a ligand since Phase 2 and the rule lived
/// in `Defaults.ligandAppearance`, **which production code never called** —
/// only `StyleTests.ligandDefault` did. So a residue opened by a click, the
/// commonest sticks in the app, came out one flat colour with its oxygens
/// and nitrogens indistinguishable from its carbons.
///
/// Asserted on the COLOUR INDICES a built scene carries, which is where the
/// defect was: the bonds and the geometry were correct and a test of either
/// would have passed.
@Suite("sticks are element-coloured by default")
struct ElementDefaultTests {

    static func structure(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// The scene a script builds, with the colour index of every atom.
    static func built(_ lines: [String], in s: Structure)
        throws -> (colour: (Int) -> UInt8, notices: [String])? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        var notices: [String] = []
        let state = try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .mesh,
            notify: { notices.append($0) })
        return ({ state.geometry.colour($0) }, notices)
    }

    /// The atoms of one selection, through the same engine the renderer
    /// resolves with, filtered by element. `z: nil` is all of them.
    static func atoms(of phrase: String, z: Int32? = nil,
                      in s: Structure) throws -> [Int] {
        let object = try #require(try Canon.parse("show \(phrase)").object)
        let sel = try SelectionEngine(structure: s).resolve(object)
        return (0..<s.atomCount).filter {
            sel.contains($0) && (z == nil || s.atoms.elementZ[$0] == z!)
        }
    }

    /// **THE ONE THAT FAILS WITHOUT THE DEFAULT.** ATP's nitrogens,
    /// oxygens and phosphorus must not share the colour index its carbons
    /// have: that is exactly what "C=current, N=blue, O=red" means, and
    /// before 2026-12-02 every atom of the ligand carried the same index.
    @Test("a ligand shown as sticks has its heteroatoms apart from its carbons")
    func ligandSticksAreCPK() throws {
        let s = try Self.structure("1atp")
        guard let (colour, notices) = try Self.built(
            ["show the protein as cartoon", "show ATP as sticks"], in: s)
        else { return }
        let carbons = try Self.atoms(of: "ATP", z: 6, in: s)
        let nitrogens = try Self.atoms(of: "ATP", z: 7, in: s)
        let oxygens = try Self.atoms(of: "ATP", z: 8, in: s)
        try #require(!carbons.isEmpty && !nitrogens.isEmpty && !oxygens.isEmpty,
                     "1ATP's ATP has \(carbons.count) C, \(nitrogens.count) N and \(oxygens.count) O; the fixture is not what this test is about")
        let c = Set(carbons.map(colour))
        #expect(c.count == 1, "the carbons took \(c.count) colours")
        for (name, set) in [("nitrogen", nitrogens), ("oxygen", oxygens)] {
            let other = Set(set.map(colour))
            #expect(other.isDisjoint(with: c),
                    "ATP's \(name)s share a colour index with its carbons: \(other) against \(c)")
        }
        #expect(Set([nitrogens, oxygens].map { Set($0.map(colour)) }).count == 2,
                "nitrogen and oxygen came out the same colour")
        #expect(notices.contains { $0.hasPrefix("element") },
                "the default was applied and said nothing: \(notices)")
    }

    /// **AND IT IS A DEFAULT, so a stated scheme beats it.** `colour … by
    /// b-factor` over the same atoms must survive the sticks: a default that
    /// overwrote what the author asked for would be worse than no default.
    @Test("a stated colour scheme is not overwritten by the element default")
    func statedSchemeWins() throws {
        let s = try Self.structure("1atp")
        guard let (plain, _) = try Self.built(
                ["show ATP as sticks"], in: s),
              let (ramped, _) = try Self.built(
                ["show ATP as sticks", "colour ATP by b-factor"], in: s)
        else { return }
        let oxygens = try Self.atoms(of: "ATP", z: 8, in: s)
        try #require(!oxygens.isEmpty)
        let cpk = Set(oxygens.map(plain))
        let byB = Set(oxygens.map(ramped))
        #expect(cpk.count == 1, "CPK gives every oxygen one index")
        #expect(byB != cpk,
                "`colour ATP by b-factor` left the oxygens on CPK \(cpk)")
    }

    /// **SPHERES ARE NOT TOUCHED.** The default is for the bond styles:
    /// a space-filling picture is about shape, and recolouring every
    /// van der Waals figure in the app is not what was asked for.
    @Test("spheres keep the colour the script gave them")
    func spheresAreLeftAlone() throws {
        let s = try Self.structure("1atp")
        guard let (colour, _) = try Self.built(
            ["show ATP as spheres", "colour ATP in yellow"], in: s)
        else { return }
        let all = try Self.atoms(of: "ATP", in: s)
        try #require(!all.isEmpty)
        #expect(Set(all.map(colour)).count == 1,
                "`show ATP as spheres` was given element colours it did not ask for")
    }
}

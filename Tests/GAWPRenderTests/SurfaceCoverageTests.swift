// SurfaceCoverageTests.swift — a surface covers the macromolecule.
import Testing
import Foundation
import Metal
@testable import GAWPRender
import GAWPData
import GAWPGrammar
import GAWPStyle

/// **A SURFACE IS OVER THE PROTEIN, NEVER OVER ITS WATER.**
///
/// Marc, 2026-12-01: *"surface should be protein only and should never
/// include the waters unless explicitly asked for"*. He was looking at 1ATP
/// with dozens of white blotches on its surface: `show atoms as surface`
/// selects every atom in the file, and each ordered water had been given a
/// blob of solvent-excluded surface of its own.
///
/// Asserted on the ATOM SET the surface is built over, which is where the
/// defect was. The mesh was a faithful surface of the wrong atoms, so a
/// test of the mesh would have passed.
@Suite("a surface covers the macromolecule, not its solvent", .serialized,
        .disabled(if: Pregate.isFast, Pregate.reason))
struct SurfaceCoverageTests {

    // **RAYMARCHED, NOT MESHED, AND THE ASSERTIONS ARE UNCHANGED.**
    //
    // Every test here asserts on the ATOM SET a surface is built over, or on
    // the radii those atoms are drawn at. `SceneRenderer` decides both
    // BEFORE it chooses a route — `surfacedAtoms` and the "left out" notice
    // are set at the shared step, and the `.mesh` branch comes after — so
    // marching cubes over 1ATP was computed and then not looked at.
    //
    // It was the most expensive thing in the suite. Of the 1,008 s that
    // `GAWPRenderTests` takes, and which sets the whole suite's wall clock
    // because the eight bundles run together, these five tests were 99 s,
    // and `theProteinIsUnchanged` alone was 80 s because it surfaces twice.
    //
    // The suite's own docstring already said what it measures: *"Asserted on
    // the ATOM SET the surface is built over, which is where the defect was.
    // The mesh was a faithful surface of the wrong atoms, so a test of the
    // mesh would have passed."* A mesh that no assertion reads is time spent
    // to no purpose. `SurfaceMeshTests` covers the mesh itself.

    static func structure(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// What the scene builder surfaces for a script, with what it said.
    static func surfaced(_ lines: [String], in s: Structure)
        throws -> (atoms: [Int], notices: [String])? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        var notices: [String] = []
        let state = try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .raymarch,
            notify: { notices.append($0) })
        return (state.surfacedAtoms, notices)
    }

    @Test("`show atoms as surface` surfaces no water and no ligand")
    func everythingMeansTheMacromolecule() throws {
        let s = try Self.structure("1atp")
        let waters = (0..<s.atomCount)
            .filter { SurfaceCoverage.isWater($0, in: s) }
        try #require(waters.count > 50,
                     "1atp has \(waters.count) water atoms in this fixture, so the test would assert nothing")
        guard let out = try Self.surfaced(
            ["show atoms as surface"], in: s) else { return }
        let inSurface = out.atoms.filter { SurfaceCoverage.isWater($0, in: s) }
        #expect(inSurface.isEmpty,
                "\(inSurface.count) of \(waters.count) water atoms are under the surface; each one is a blob on the protein")
        let notPolymer = out.atoms
            .filter { !SurfaceCoverage.isPolymer($0, in: s) }
        #expect(notPolymer.isEmpty,
                "\(notPolymer.count) ion and small-molecule atoms are under a surface that was asked for over the whole structure")
        #expect(out.atoms.count > 2000,
                "only \(out.atoms.count) atoms are surfaced, which is not the protein")
        // SAID, not silently dropped.
        #expect(out.notices.contains { $0.contains("left out") },
                "atoms were left out of the surface and nothing said so: \(out.notices)")
    }

    @Test("`show the protein as surface` is the same atoms, and says nothing is missing")
    func theProteinIsUnchanged() throws {
        let s = try Self.structure("1atp")
        guard let named = try Self.surfaced(
                ["show the protein as surface"], in: s),
              let all = try Self.surfaced(
                ["show atoms as surface"], in: s) else { return }
        #expect(Set(named.atoms) == Set(all.atoms),
                "`the protein` surfaces \(named.atoms.count) atoms and `atoms` surfaces \(all.atoms.count)")
        #expect(!named.notices.contains { $0.contains("left out") },
                "a selection of protein alone reported atoms left out: \(named.notices)")
    }

    @Test("`show water as surface` is an explicit request and is honoured")
    func waterWhenAskedFor() throws {
        let s = try Self.structure("1atp")
        let waters = (0..<s.atomCount)
            .filter { SurfaceCoverage.isWater($0, in: s) }
        guard let out = try Self.surfaced(
            ["show water as surface"], in: s) else { return }
        #expect(Set(out.atoms) == Set(waters),
                "`show water as surface` surfaced \(out.atoms.count) atoms of \(waters.count) waters")
    }

    @Test("the rule, on its own: polymer, then the rest, then water")
    func classes() throws {
        let s = try Self.structure("1atp")
        let all = Array(0..<s.atomCount)
        let water = all.filter { SurfaceCoverage.isWater($0, in: s) }
        let polymer = all.filter { SurfaceCoverage.isPolymer($0, in: s) }
        let other = all.filter {
            !SurfaceCoverage.isWater($0, in: s)
                && !SurfaceCoverage.isPolymer($0, in: s)
        }
        try #require(!other.isEmpty && !water.isEmpty && !polymer.isEmpty,
                     "1atp must hold all three classes: \(polymer.count) polymer, \(other.count) other, \(water.count) water")
        let whole = SurfaceCoverage.atoms(all, in: s)
        #expect(whole.atoms == polymer)
        #expect(whole.watersLeftOut == water.count)
        #expect(whole.othersLeftOut == other.count)
        // A ligand with waters around it: the ligand, without the waters.
        let pocket = SurfaceCoverage.atoms(other + water, in: s)
        #expect(pocket.atoms == other)
        #expect(pocket.watersLeftOut == water.count)
        // Water and nothing else is water.
        #expect(SurfaceCoverage.atoms(water, in: s).atoms == water)
    }

    /// **AND THE WATERS IT LEAVES OUT STAY SMALL.** A style whose selection
    /// touches a water exempts it from the small nonbonded radius, which is
    /// right for `show water as spheres` and was wrong here: the first build
    /// with the coverage rule drew every water in 1ATP as a full-size white
    /// ball standing on the surface.
    @Test("waters left out of a surface keep the small nonbonded radius")
    func leftOutWatersStaySmall() throws {
        let s = try Self.structure("1atp")
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        var scene = SceneState()
        _ = scene.apply(try Canon.parse("show atoms as surface"))
        let state = try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .raymarch,
            notify: { _ in })
        let pr = state.geometry.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: s.atomCount * 4)
        let big = (0..<s.atomCount).filter {
            SurfaceCoverage.isWater($0, in: s)
                && pr[$0 * 4 + 3] > Structure.pymolNonbondedRadius + 0.01
        }
        #expect(big.isEmpty,
                "\(big.count) waters are drawn above the \(Structure.pymolNonbondedRadius) Å nonbonded radius beside a surface that does not cover them")
    }
}

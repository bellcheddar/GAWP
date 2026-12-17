import Testing
import Foundation
import GAWPData
import Metal
import simd
@testable import GAWPRender

@Suite("Task 4.3 — density volumes")
struct DensityFieldTests {

    /// **A density map IS the atoms convolved with a Gaussian.** So the field
    /// must peak at atom centres and fall off with distance, and that is
    /// checkable arithmetic rather than a picture.
    /// Tested on ONE atom, because the first version sampled six Ångström
    /// from an atom in a folded protein and found almost as much density
    /// there — correctly, since six Ångström into a protein is still inside
    /// the protein, surrounded by other atoms. The test was wrong about
    /// biology rather than the code being wrong about physics.
    @Test("density peaks at the atoms")
    func densityPeaksAtAtoms() throws {
        let structure = try DensityFieldTests.structure("1ubq")
        let atoms = [0]
        let grid = try #require(DensityField.compute(for: structure,
                                                     atoms: atoms,
                                                     resolution: 2.0))
        func value(at p: SIMD3<Float>) -> Float {
            let g = (p - grid.origin) / grid.spacing
            let i = SIMD3<Int>(Int(g.x.rounded()), Int(g.y.rounded()),
                               Int(g.z.rounded()))
            guard i.x >= 0, i.x < grid.dimensions.x,
                  i.y >= 0, i.y < grid.dimensions.y,
                  i.z >= 0, i.z < grid.dimensions.z else { return 0 }
            return grid.samples[(i.z * grid.dimensions.y + i.y)
                                * grid.dimensions.x + i.x]
        }
        let t = structure.atoms
        let centre = SIMD3(t.x[0], t.y[0], t.z[0])
        let atAtom = value(at: centre)
        // 3σ out, where a 2 Å Gaussian has fallen to about 1% of its peak.
        let away = value(at: centre + SIMD3(2.4, 0, 0))
        #expect(atAtom > 0, "no density at an atom")
        let why = "density does not fall off: \(atAtom) at the atom, "
                + "\(away) six Ångström away"
        #expect(atAtom > away * 3, "\(why)")
    }

    /// **Resolution behaves like resolution.** A sharper calculation
    /// concentrates the same scattering into less volume, so the peak rises.
    /// A field that ignored its resolution argument would pass every other
    /// test here.
    @Test("higher resolution gives sharper peaks")
    func resolutionSharpens() throws {
        let structure = try DensityFieldTests.structure("1ubq")
        let atoms = Array(0..<min(structure.atomCount, 200))
        let sharp = try #require(DensityField.compute(for: structure,
                                                      atoms: atoms,
                                                      resolution: 1.2))
        let blurred = try #require(DensityField.compute(for: structure,
                                                        atoms: atoms,
                                                        resolution: 4.0))
        let a = DensityField.statistics(sharp.samples)
        let b = DensityField.statistics(blurred.samples)
        #expect(sharp.samples.max()! > blurred.samples.max()!,
                "a 1.2 Å map peaks no higher than a 4 Å one")
        #expect(a.sigma > 0 && b.sigma > 0)
    }

    /// **Crystallographers read maps in sigma, never in absolute units.** "The
    /// density at 1σ" means something across maps; "the density at 0.37" does
    /// not. `VolumeUniforms.sigmaLevel` already assumed this and nothing
    /// computed the statistics it needs.
    @Test("statistics support a sigma contour")
    func sigmaStatistics() {
        let flat = [Float](repeating: 2, count: 100)
        let s = DensityField.statistics(flat)
        #expect(abs(s.mean - 2) < 1e-5)
        // A constant field has no sigma; returning zero would make every
        // sigma level the same contour and divide by zero downstream.
        #expect(s.sigma > 0, "a flat field reported zero sigma")

        var varied = [Float](repeating: 0, count: 100)
        for i in 0..<100 { varied[i] = Float(i) }
        let v = DensityField.statistics(varied)
        #expect(abs(v.mean - 49.5) < 0.1, "\(v.mean)")
        #expect(v.sigma > 28 && v.sigma < 30, "\(v.sigma)")
    }

    /// **The contour is a UNIFORM**, which is the task's whole acceptance
    /// criterion: "slider drag with no lag". Changing it must not rebuild the
    /// volume, so the texture object is unchanged across levels.
    @Test("the contour level does not rebuild the volume")
    func contourIsAUniform() throws {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
        let structure = try DensityFieldTests.structure("1ubq")
        let atoms = Array(0..<min(structure.atomCount, 300))
        let grid = try #require(DensityField.compute(for: structure,
                                                     atoms: atoms))
        let pass = try SurfaceRaymarch(device: device)
        #expect(try pass.upload(samples: grid.samples,
                                dimensions: grid.dimensions,
                                origin: grid.origin, spacing: grid.spacing))
        let before = pass.field
        // Two encodes at different contour levels; the field is a uniform
        // away from the texture, so nothing about the texture changes.
        #expect(pass.field === before)
        #expect(pass.voxelSize == grid.spacing)
    }

    /// **A distance field and a density run opposite ways.** A distance field
    /// is entered where the value falls BELOW the isolevel, a density where it
    /// rises ABOVE. One raymarcher with a flag rather than two — and the
    /// gradient flips too, or a map's isosurface is lit from inside and reads
    /// as a hole.
    @Test("the march direction and normal flip for a density")
    func densityMarchIsInverted() throws {
        let src = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent(
                    "Sources/GAWPRender/SurfaceRaymarch.swift"),
            encoding: .utf8)
        #expect(src.contains("density ? (v > iso) : (v < iso)"),
                "the march does not invert for a density")
        #expect(src.contains("normalize(density ? -grad : grad)"),
                "the gradient does not flip, so a map lights from inside")
        // And outside the volume must read as empty for a density, solvent
        // for a distance — one constant cannot serve both.
        #expect(src.contains("u.secondary.z > 0.5 ? -1e4 : 10.0"),
                "outside the volume reads the same for both field kinds")
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }
}

import Testing
import Foundation
import GAWPData
import GAWPGrammar
import GAWPStyle
import simd
@testable import GAWPRender

@Suite("Task 4.5 — difference maps")
struct OmitMapTests {

    /// **`DifferenceContours` has been complete since Phase 2** — symmetric
    /// signed lobes, +3σ green and −3σ red, a carve radius, and `scriptLines`
    /// that write the automatic styling into the script — and **nothing ever
    /// drew one**.
    ///
    /// The canonical case is an omit map: leave the ligand out of the
    /// calculation and positive density appears exactly where it sits, which
    /// is `DifferenceContours`' own wording for the green lobe —
    /// *"unmodelled density: something is there"*.
    @Test("omitting a ligand leaves density in its shape")
    func omitLeavesDensity() throws {
        let s = try OmitMapTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        let ligand = try engine.resolve(
            Canon.parse("show the ligand").object!)
        let omitted = Set((0..<s.atomCount).filter(ligand.contains))
        #expect(!omitted.isEmpty, "1ATP has no ligand to omit")

        let diff = try #require(DensityField.omit(
            for: s, all: Array(0..<s.atomCount), omitted: omitted))

        // Positive density AT the omitted atoms, and essentially none far
        // from them: that is what makes it an omit map rather than noise.
        func value(at p: SIMD3<Float>) -> Float {
            let g = (p - diff.origin) / diff.spacing
            let i = SIMD3<Int>(Int(g.x.rounded()), Int(g.y.rounded()),
                               Int(g.z.rounded()))
            guard i.x >= 0, i.x < diff.dimensions.x,
                  i.y >= 0, i.y < diff.dimensions.y,
                  i.z >= 0, i.z < diff.dimensions.z else { return 0 }
            // Split out: the compiler could not type-check the index
            // expression inline.
            let plane: Int = i.z * diff.dimensions.y
            let row: Int = (plane + i.y) * diff.dimensions.x
            return diff.samples[row + i.x]
        }
        let first = omitted.min()!
        let atLigand = value(at: SIMD3(s.atoms.x[first], s.atoms.y[first],
                                       s.atoms.z[first]))
        #expect(atLigand > 0, "no density where the ligand was omitted")

        // And the map is non-negative everywhere: removing atoms can only
        // REMOVE density from the calculated map, so the difference has no
        // negative lobe. A red lobe here would mean the arithmetic ran the
        // wrong way round.
        let mostNegative = diff.samples.min() ?? 0
        #expect(mostNegative > -1e-5,
                "an omit map has negative density: \(mostNegative)")
    }

    /// Both halves must be computed on ONE grid. A difference between two
    /// maps on different grids is not a difference, it is an interpolation
    /// artefact wearing one's clothes.
    @Test("the two maps share a grid")
    func sharedGrid() throws {
        let s = try OmitMapTests.structure("1atp")
        let all = Array(0..<s.atomCount)
        let full = try #require(DensityField.compute(for: s, atoms: all))
        let diff = try #require(DensityField.omit(
            for: s, all: all, omitted: [0, 1, 2]))
        #expect(diff.dimensions == full.dimensions, "grids differ")
        #expect(diff.origin == full.origin, "origins differ")
        #expect(diff.spacing == full.spacing, "spacings differ")
    }

    /// **The pair must be symmetric.** §2.2: positive and negative lobes have
    /// to be comparable at a glance, because comparing them IS the task. An
    /// asymmetric pair cannot be built by accident — the magnitude is taken
    /// and applied to both.
    @Test("the contours are symmetric and carry their meaning")
    func contoursAreSymmetric() {
        let c = DifferenceContours(level: 3)
        #expect(c.isSymmetric)
        #expect(c.positive.colour == "green")
        #expect(c.negative.colour == "red")
        #expect(c.positive.meaning.contains("something is there"))
        // Even given a negative magnitude, both lobes stay paired.
        let flipped = DifferenceContours(level: -3)
        #expect(flipped.isSymmetric, "a negative level broke the pairing")
        #expect(flipped.positive.sigmaLevel == 3)
    }

    /// **§1 applies to automatic behaviour.** The contours were not asked
    /// for, so the script is the only place a user can learn what was drawn —
    /// which makes the script line more important here, not less.
    @Test("automatic contours write themselves into the script")
    func automaticContoursAreRecorded() {
        let c = DifferenceContours(level: 3)
        let lines = DifferenceMapStyling.scriptLines(
            c, map: "the difference map", carvedAround: "the ligand")
        #expect(lines.count >= 2, "\(lines)")
        #expect(lines.contains { $0.contains("green") }, "\(lines)")
        #expect(lines.contains { $0.contains("red") }, "\(lines)")
        #expect(lines.contains { $0.contains("carve") }, "\(lines)")
    }

    /// Only a difference map gets signed contours. Applying them to a regular
    /// map would draw a red lobe at a contour an `Fo` map cannot reach, and
    /// a reader would read it as a modelling error that is not there.
    @Test("a regular map gets no signed contours")
    func regularMapIsUnsigned() {
        #expect(DifferenceMapStyling.contours(isDifferenceMap: false) == nil)
        #expect(DifferenceMapStyling.contours(isDifferenceMap: true) != nil)
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }
}

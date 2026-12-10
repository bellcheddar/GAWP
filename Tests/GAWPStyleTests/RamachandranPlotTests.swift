import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

/// **The Ramachandran overlay's arithmetic.**
///
/// The plot is square, φ across and ψ up, both −180° to +180° — the
/// convention every Ramachandran in the literature uses. Getting that
/// backwards produces a plot that looks plausible and is TRANSPOSED, which a
/// reader cannot catch by looking: the favoured regions of a transposed
/// Ramachandran are still blobs in roughly the right part of the square.
@Suite("the Ramachandran overlay")
struct RamachandranPlotTests {

    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    // MARK: the mapping

    @Test("the angle range maps to the unit square")
    func unitMapping() {
        #expect(RamachandranPlot.unit(-180) == 0, "−180° is the left edge")
        #expect(RamachandranPlot.unit(180) == 1, "+180° is the right edge")
        #expect(abs(RamachandranPlot.unit(0) - 0.5) < 1e-9, "0° is the centre")
    }

    /// AND IT INVERTS. A click has to become angles again for a tooltip to
    /// state them.
    @Test("unit and degrees are inverses")
    func inverse() {
        for d in stride(from: Float(-180), through: 180, by: 45) {
            let back = RamachandranPlot.degrees(fromUnit: RamachandranPlot.unit(d))
            #expect(abs(back - d) < 0.001, "\(d)° came back as \(back)°")
        }
    }

    @Test("angles outside the range are clamped, not wrapped")
    func clamped() {
        #expect(RamachandranPlot.unit(-200) == 0, "an out-of-range angle wrapped")
        #expect(RamachandranPlot.unit(200) == 1, "an out-of-range angle wrapped")
    }

    // MARK: the points

    /// 1UBQ has 76 residues; the two termini have no complete φ/ψ pair, so
    /// 74 is what `gawp-cli rama` reports and what must be plotted.
    @Test("every residue with both angles is placed, and no others")
    func placesTheRightResidues() throws {
        let placed = RamachandranPlot.place(try Self.ubiquitin())
        #expect(placed.count == 74,
                "placed \(placed.count) points; `gawp-cli rama` reports 74")
        for p in placed {
            #expect(p.x >= 0 && p.x <= 1, "x out of the square: \(p.x)")
            #expect(p.y >= 0 && p.y <= 1, "y out of the square: \(p.y)")
        }
    }

    /// **φ ACROSS, ψ UP.** Asserted against the measured angles rather than
    /// against a second copy of the formula, so a transposed plot fails.
    @Test("x is phi and y is psi")
    func notTransposed() throws {
        let placed = try #require(RamachandranPlot.place(try Self.ubiquitin()).first)
        #expect(abs(placed.x - RamachandranPlot.unit(placed.phi)) < 1e-9,
                "x is not phi")
        #expect(abs(placed.y - RamachandranPlot.unit(placed.psi)) < 1e-9,
                "y is not psi")
    }

    // MARK: the interaction

    /// NEAREST, not first-within. Two points can both be inside the radius,
    /// and taking the first would select whichever came earlier in the file —
    /// a selection the user cannot predict or repeat.
    @Test("a click takes the nearest point")
    func nearestWins() {
        let a = RamachandranPlot.Placed(residueIndex: 1, x: 0.50, y: 0.50,
                                        region: .favoured, category: .general,
                                        phi: 0, psi: 0)
        let b = RamachandranPlot.Placed(residueIndex: 2, x: 0.52, y: 0.50,
                                        region: .favoured, category: .general,
                                        phi: 0, psi: 0)
        let hit = RamachandranPlot.hit(x: 0.515, y: 0.50, in: [a, b],
                                       radius: 0.1)
        #expect(hit?.residueIndex == 2, "took \(String(describing: hit?.residueIndex))")
    }

    @Test("a click that misses everything selects nothing")
    func missesCleanly() {
        let a = RamachandranPlot.Placed(residueIndex: 1, x: 0.5, y: 0.5,
                                        region: .favoured, category: .general,
                                        phi: 0, psi: 0)
        #expect(RamachandranPlot.hit(x: 0.0, y: 0.0, in: [a], radius: 0.05) == nil,
                "a distant click hit a point")
    }

    /// §1: A CLICK WRITES A STATEMENT. It does not reach into the scene —
    /// the same rule the lasso follows, and what keeps the script the state.
    @Test("a click writes a select statement that parses")
    func clickWritesAStatement() throws {
        let s = try Self.ubiquitin()
        let placed = try #require(RamachandranPlot.place(s).first)
        let line = try #require(RamachandranPlot.statement(for: placed, in: s))
        #expect(line.hasPrefix("select residue "), "wrote: \(line)")
        // IT MUST PARSE. A click that writes a line the grammar refuses is
        // worse than a click that does nothing.
        let parsed = try #require(try? Canon.parse(line))
        #expect(parsed.render() == line, "the written line is not canonical: \(line)")
    }

    @Test("selected residues are found among the points")
    func selectionMapsBack() throws {
        let placed = RamachandranPlot.place(try Self.ubiquitin())
        let want = Set(placed.prefix(3).map(\.residueIndex))
        let got = RamachandranPlot.selected(placed, residues: want)
        #expect(got.count == 3, "matched \(got.count) of 3")
    }

    /// §9 MODEL HONESTY, SAID WHERE A READER CAN FIND IT.
    ///
    /// The caption carried the basis until Marc had it taken off the panel
    /// on 2026-12-09. The CLAIM did not go — it moved to the help page's
    /// Ramachandran entry — and this test moved with it, because a claim
    /// whose test was deleted is a claim that leaves quietly next time.
    @Test("the basis is said in the help page, and not under the plot")
    func captionIsHonest() throws {
        let caption = RamachandranPlot.caption(RamachandranPlot.place(try Self.ubiquitin()))
        #expect(caption.contains("74 residues"), "\(caption)")
        #expect(!caption.contains(Ramachandran.basis),
                "the basis is back under the plot: \(caption)")
        let help = HelpContent.panels
            .first { $0.title == "Ramachandran" }?.says ?? ""
        #expect(help.contains("MolProbity"),
                "nothing now tells a reader these are not MolProbity contours: \(help)")
        #expect(!Ramachandran.isMolProbityEquivalent,
                "if this is now MolProbity-equivalent the help page should say so")
    }
}

/// **The overlay is script state, not view state.**
///
/// §1 makes the script the state: an overlay toggled by a click with no line
/// behind it is state the script cannot reproduce, and the figure would not
/// regenerate from its own provenance.
@Suite("show and hide the ramachandran")
struct RamachandranStateTests {

    static func scene(_ lines: [String]) -> SceneState {
        var scene = SceneState()
        for l in lines {
            if let st = try? Canon.parse(l) { scene.apply(st) }
        }
        return scene
    }

    @Test("show turns it on and hide turns it off")
    func toggles() {
        #expect(!Self.scene(["load 1ubq"]).ramachandranShown,
                "the overlay is on before anything asked for it")
        #expect(Self.scene(["load 1ubq", "show the ramachandran"]).ramachandranShown,
                "`show the ramachandran` did not turn it on")
        #expect(!Self.scene(["load 1ubq", "show the ramachandran",
                             "hide the ramachandran"]).ramachandranShown,
                "`hide the ramachandran` did not turn it off")
    }

    /// IT IS NOT THE MAP. Two overlays keyed off the same word would make
    /// `show the map` draw a Ramachandran.
    @Test("the map and the plot are separate")
    func notTheMap() {
        let s = Self.scene(["load 1ubq", "show the map"])
        #expect(s.mapShown, "the map did not turn on")
        #expect(!s.ramachandranShown, "showing the map turned on the plot")
    }
}

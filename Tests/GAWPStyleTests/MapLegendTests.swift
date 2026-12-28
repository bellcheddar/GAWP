import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

/// **THE DENSITY KEY, AND EVERY SENTENCE ITS CONTROLS WRITE.**
///
/// Marc, 2026-12-28: *"On loading density, let[']s add an interactive
/// legend with colors to denote map types, toggles them on/off and drop
/// down sliders to change sigma, radius and any other obvious settings"*.
///
/// `NavigationControlTests` already walks every slider in the navigation
/// panel and parses the statement it would say at each step, because a
/// slider that emits a phrase GAWP refuses fails only when somebody drags
/// it. These sliders get the same treatment, and one more that the
/// navigation panel does not need: a σ control has to name the map that is
/// ON SCREEN, or dragging it replaces a difference map with the 2mFo−DFc
/// one and says nothing.
@Suite("the density key")
struct MapLegendTests {

    static func scene(_ lines: [String]) -> SceneState {
        var scene = SceneState()
        for l in lines {
            if let st = try? Canon.parse(l) { scene.apply(st) }
        }
        return scene
    }

    @Test("no map in the figure, no key")
    func noKeyWithoutAMap() {
        #expect(MapLegend.of(Self.scene(["load 1atp"])) == nil,
                "a key appeared for a figure with no density in it")
        #expect(MapLegend.of(Self.scene(["load 1atp", "show the map",
                                         "hide the map"])) == nil,
                "the key outlived the map it explains")
    }

    /// **THE DEFECT THIS SUITE FOUND ON ITS FIRST RUN.**
    ///
    /// `show the map` set `mapShown` and NOTHING cleared it, so `hide the
    /// map` fell through to `hidden`, a set of selection keys that
    /// `SceneRenderer`'s map branch never reads. The sentence went into
    /// the script, the card reported success, and the contour stayed on
    /// screen. Asserted here directly rather than only through the key,
    /// because the sentence is older than the key and is written by the
    /// ruler pull-down's `Density` item too.
    @Test("hide the map takes the density out of the scene")
    func hideTakesTheMapOff() {
        for noun in ["the map", "the difference map", "the electron density"] {
            let s = Self.scene(["load 1atp", "show the map",
                                "hide \(noun)"])
            #expect(!s.mapShown,
                    "`hide \(noun)` left the map in the scene")
        }
        let residual = Self.scene(["load 1atp", "show the difference map",
                                   "hide the map"])
        #expect(!residual.mapShown,
                "`hide the map` left a difference map in the scene")
    }

    @Test("the row that is on is the map that is on")
    func rowsFollowTheScene() throws {
        let plain = try #require(
            MapLegend.of(Self.scene(["load 1atp", "show the map"])))
        #expect(plain.kinds.first(where: { $0.title == "2mFo−DFc" })?.shown
                == true)
        #expect(plain.kinds.first(where: { $0.title == "mFo−DFc" })?.shown
                == false)
        let residual = try #require(
            MapLegend.of(Self.scene(["load 1atp",
                                     "show the difference map"])))
        #expect(residual.kinds.first(where: { $0.title == "mFo−DFc" })?.shown
                == true)
        #expect(residual.kinds.first(where: { $0.title == "2mFo−DFc" })?.shown
                == false)
    }

    /// **GREEN, RED AND BLUE, FROM THE TABLE THE RENDERER READS.**
    ///
    /// `SceneRenderer` used to pick its slots by index with a `// green/blue`
    /// comment beside them. A key choosing its swatches independently would
    /// be a second opinion about what colour the density on screen is, and
    /// the two would drift the first time either moved.
    @Test("a swatch is the slot the renderer uploads")
    func swatchesMatchTheMesh() throws {
        let residual = try #require(
            MapLegend.of(Self.scene(["load 1atp",
                                     "show the difference map"])))
        let row = try #require(
            residual.kinds.first { $0.title == "mFo−DFc" })
        #expect(row.lobes.map(\.hue) == ["green", "red"])
        #expect(MapContourColour.slot("green")
                == PaletteSlots.hue(4, step: .base))
        #expect(MapContourColour.slot("red")
                == PaletteSlots.hue(0, step: .base))
        #expect(MapContourColour.slot("blue")
                == PaletteSlots.hue(7, step: .base))
    }

    /// **A ROW THAT IS OFF SHOWS ITS OWN CONVENTION.**
    ///
    /// Photographed on 1ATP before anything else: with a 2mFo−DFc map at
    /// 1 σ the `mFo−DFc` row read `+1 σ · −1 σ`, because both rows were
    /// built from `scene.mapSigma`. A difference map at 1 σ is a screen of
    /// noise, so the row was advertising the wrong thing as the result of
    /// clicking it.
    @Test("the row that is off names the level it would arrive at")
    func offRowShowsItsOwnLevel() throws {
        let plain = try #require(
            MapLegend.of(Self.scene(["load 1atp", "show the map"])))
        let off = try #require(plain.kinds.first { $0.title == "mFo−DFc" })
        #expect(off.lobes.map(\.label) == ["+3 σ", "−3 σ"],
                """
                the difference row read \(off.lobes.map(\.label)) beside a \
                2mFo−DFc map — it is showing the other map's level
                """)
        let on = try #require(plain.kinds.first { $0.title == "2mFo−DFc" })
        #expect(on.lobes.map(\.label) == ["1 σ"])
    }

    /// Every value of every slider, parsed. The whole range, in the
    /// control's own step — not the ends, because a template is wrong in
    /// the middle exactly as often as at an end.
    @Test("every sentence the key can write is one GAWP takes")
    func everySentenceParses() throws {
        for lines in [["load 1atp", "show the map"],
                      ["load 1atp", "show the difference map"]] {
            let legend = try #require(MapLegend.of(Self.scene(lines)))
            #expect(!legend.statements.isEmpty)
            for said in legend.statements {
                #expect((try? Canon.parse(said)) != nil,
                        """
                        `\(said)` is a sentence the key writes and the \
                        grammar refuses, after \(lines)
                        """)
            }
        }
    }

    /// **THE TRAP THIS SUITE EXISTS FOR.**
    ///
    /// `show the map at 3 sigma` sets `mapKind` to 2mFo−DFc, because the
    /// scene reads the noun. So a σ slider that said `the map` while a
    /// difference map was on screen would swap the map out from under the
    /// person dragging it — and the figure would change kind with nothing
    /// said about it. Checked by RUNNING each sentence, not by reading the
    /// template: the template is the thing under test.
    @Test("dragging a slider never changes which map is shown")
    func slidersKeepTheKind() throws {
        for (lines, kind) in [(["load 1atp", "show the map"],
                               MapKind.twoFoFc),
                              (["load 1atp", "show the difference map"],
                               MapKind.difference)] {
            let legend = try #require(MapLegend.of(Self.scene(lines)))
            for control in legend.controls {
                for v in control.values {
                    guard let said = control.sentence(at: v, basis: nil)
                    else { continue }
                    let after = Self.scene(lines + [said])
                    #expect(after.mapKind == kind,
                            """
                            `\(said)` turned a \(kind) map into a \
                            \(after.mapKind) one
                            """)
                    #expect(after.mapShown,
                            "`\(said)` took the map out of the figure")
                }
            }
        }
    }

    /// The σ slider must be able to reach the convention for the map it
    /// belongs to, and must not offer a level that is noise for it. Marc's
    /// table, 2026-12-12: 1.0 σ for 2mFo−DFc (0.8–1.5), ±3.0 σ for
    /// mFo−DFc (2.5–3.5).
    @Test("each map's contour slider covers its own convention")
    func sigmaRangesFollowTheKind() throws {
        func sigma(_ lines: [String]) throws -> NavigationPanel.Control {
            let legend = try #require(MapLegend.of(Self.scene(lines)))
            return try #require(legend.controls.first { $0.label == "contour" })
        }
        let plain = try sigma(["load 1atp", "show the map"])
        #expect(plain.lowest <= 0.8 && plain.highest >= 1.5)
        let residual = try sigma(["load 1atp", "show the difference map"])
        #expect(residual.lowest <= 2.5 && residual.highest >= 3.5)
        #expect(residual.lowest > plain.lowest,
                """
                a difference map's slider reaches down into 2mFo−DFc \
                territory, where its contour is a screen of noise
                """)
    }

    /// A carve of nothing is a figure of nothing. §2.2 decision 1 adds the
    /// carve because *"a whole map is visual fog"*; a slider whose bottom
    /// end blanks the density would be a control with an end nobody wants.
    @Test("the carve slider cannot carve the map away")
    func carveHasAFloor() throws {
        let legend = try #require(
            MapLegend.of(Self.scene(["load 1atp", "show the map"])))
        let carve = try #require(legend.controls.first { $0.label == "carve" })
        #expect(carve.lowest >= 1.0)
    }

    /// Marc asked for *"sigma, radius and any other obvious settings"*.
    /// Named rather than counted, so a fourth control added tomorrow does
    /// not fail a check that was only ever counting.
    @Test("the key carries the three sliders it claims")
    func theThreeSliders() throws {
        let legend = try #require(
            MapLegend.of(Self.scene(["load 1atp", "show the map"])))
        let labels = legend.controls.map(\.label)
        for wanted in ["contour", "carve", "sharpen"] {
            #expect(labels.contains(wanted),
                    "the key offers \(labels) and not `\(wanted)`")
        }
    }
}

import Testing
import Foundation
@testable import GAWPStyle
@testable import GAWPData

/// **THE FIGURE'S OWN 64 SLOTS, which replaced nine approximations.**
///
/// Marc, on 1UBQ coloured by B-factor as a surface: banded, "6 distinct over
/// 602 atoms", with magenta patches in the low-B core under a key containing
/// no magenta. `ColourScheme.stops` sampled the ramp nine times and pushed
/// each sample through `nearestPaletteIndex` — a search over twelve hues ×
/// five steps — so several collided and one landed on a hue viridis does not
/// contain. Its own comment said the fix "is worth doing and is not worth
/// doing today".
@Suite("the figure's scale block")
struct ScaleBlockTests {
    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    /// **EVERY BAND IS ALPHAFOLD'S OWN COLOUR**, not the nearest palette hue
    /// to it. STYLE.md §4 on pLDDT: those cut points and colours are "read
    /// instantly by everyone; deviating is harmful" — and the key was drawn
    /// from `ramp.legend()`, which always had the real ones, so the figure
    /// and its key disagreed about what blue means.
    @Test("a banded ramp's slots hold the bands' exact colours")
    func bandsAreExact() throws {
        let r = Ramps.pLDDT
        let block = PaletteSlots.scaleSamples(r)
        let d = try #require(r.domain)
        #expect(!r.bands.isEmpty, "pLDDT has no bands")
        for b in r.bands {
            let mid = (max(b.lower, d.min) + min(b.upper, d.max)) / 2
            let t = (mid - d.min) / (d.max - d.min)
            let slot = Int(PaletteSlots.scaleSlot(t) ?? 0)
                - PaletteSlots.scaleBase
            let c = block[max(0, min(slot, block.count - 1))]
            let off = max(abs(c.r - b.colour.r),
                          max(abs(c.g - b.colour.g), abs(c.b - b.colour.b)))
            #expect(off < 0.01, """
                the \(b.label) band is drawn as \
                (\(String(format: "%.2f %.2f %.2f", c.r, c.g, c.b))) and \
                AlphaFold's is \
                (\(String(format: "%.2f %.2f %.2f", b.colour.r, b.colour.g, b.colour.b)))
                """)
        }
    }

    /// **THE WHOLE BLOCK IS THE RAMP**, which is what makes a colour outside
    /// the ramp impossible rather than unlikely. The magenta was a palette
    /// hue the nearest-colour search chose; nothing in these slots can be
    /// one, because they are the ramp's own samples.
    @Test("the block is the ramp and nothing else",
          arguments: [Ramps.bFactor, Ramps.rmsf, Ramps.occupancy,
                      Ramps.pLDDT])
    func blockIsTheRamp(_ r: Ramp) throws {
        let block = PaletteSlots.scaleSamples(r)
        #expect(block.count == PaletteSlots.rampSteps,
                "\(r.name) sampled \(block.count) times")
        let d = r.domain ?? (min: 0, max: 1)
        for (i, c) in block.enumerated() {
            let t = Float(i) / Float(PaletteSlots.rampSteps - 1)
            let expected = r.colour(for: d.min + (d.max - d.min) * t)
            let off = max(abs(c.r - expected.r),
                          max(abs(c.g - expected.g), abs(c.b - expected.b)))
            #expect(off < 1e-5,
                    "\(r.name) slot \(i) is not the ramp's colour there")
        }
    }

    /// **AND EVERY RAMPED PROPERTY NAMES THE RAMP ITS KEY SHOWS.**
    ///
    /// `Ramps.default(for:)` is the one owner. It named `rmsf`'s own ramp —
    /// indigo→teal→yellow over 0–5 Å — while the figure drew viridis over
    /// 0–100 Å², because every continuous property went through the B-factor
    /// ramp; and it named nothing at all for `occupancy`, which has been
    /// colouring figures since Phase 2 with no key.
    @Test("the key's ramp is the one the figure draws")
    func keyAndFigureAgree() throws {
        let s = try Self.structure("1ubq")
        for property in ["b-factor", "occupancy", "charge"] {
            let idx = try #require(ColourScheme.indices(for: property, in: s),
                                   "\(property) drew nothing")
            let ramp = try #require(Ramps.default(for: property), """
                \(property) is drawn with a ramp and names none, so its \
                figure carries no key and its colours index whichever ramp \
                the last figure left in the block
                """)
            #expect(ramp.kind != .categorical,
                    "\(property) names a categorical ramp")
            let stray = Set(idx).filter {
                !PaletteSlots.scaleSlots.contains(Int($0))
            }
            #expect(stray.isEmpty, """
                \(property) emitted \(stray.sorted()) outside the block, \
                which are palette hues and not points on \(ramp.name)
                """)
        }
    }

    /// The banding Marc reported, measured.
    @Test("1UBQ by B-factor is no longer six colours")
    func noLongerBanded() throws {
        let s = try Self.structure("1ubq")
        let idx = try #require(ColourScheme.indices(for: "b-factor", in: s))
        let distinct = Set(idx).count
        #expect(distinct > 40, """
            \(distinct) distinct colours over \(idx.count) atoms. Nine \
            samples collapsing to six was the defect.
            """)
    }
}

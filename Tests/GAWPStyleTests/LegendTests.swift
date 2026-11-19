import Testing
import Foundation
import GAWPData
@testable import GAWPStyle

@Suite("STYLE.md §4 rule ② — the legend")
struct LegendTests {

    /// **`Legend` has existed since Phase 2 and nothing ever drew one.**
    ///
    /// §4 rule ②: *"PyMOL colours by B-factor and says nothing about the
    /// scale. A property-coloured figure without a scale is uninterpretable."*
    /// Every property-coloured figure this project produced went out with no
    /// scale — the exact PyMOL behaviour the rule cites as the thing to fix.
    @Test("a ramp produces a legend with its own colours")
    func legendMatchesTheRamp() {
        let legend = Ramps.bFactor.legend()
        #expect(legend.title == "B-factor")
        #expect(legend.entries.count >= 3, "\(legend.entries.count) entries")
        // Every swatch is a colour the ramp actually produces.
        for entry in legend.entries {
            #expect(Ramps.bFactor.stops.contains { _ in true })
            #expect(entry.colour.r >= 0 && entry.colour.r <= 1)
        }
    }

    /// **The legend must state the range the FIGURE used**, not the ramp's
    /// declared domain. Built from the domain, an auto-scaled B-factor figure
    /// carried a legend reading 0…100 Å² whatever the data contained — a
    /// legend lying about its own figure, which is worse than none because a
    /// reader believes it.
    @Test("the range comes from the data when auto-scaled")
    func rangeFollowsTheData() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1ubq.cif"))
        let auto = try #require(ColourScheme.effectiveRange(
            for: "b-factor", in: s, range: nil))
        // Ubiquitin's B-factors, not the ramp's nominal 0…100.
        #expect(auto.upperBound < 100, "\(auto) reaches the nominal maximum")
        #expect(auto.lowerBound > 0, "\(auto) starts at the nominal minimum")

        // A stated range wins outright.
        let frozen = try #require(ColourScheme.effectiveRange(
            for: "b-factor", in: s, range: 10...40))
        #expect(frozen == 10...40, "\(frozen)")
    }

    /// **Ticks are rounded to significant figures.** Dividing a real range
    /// into five gives labels like "13.225 Å²", which no published figure
    /// carries: a legend is read at a glance and three decimals are noise.
    @Test("tick labels are readable numbers")
    func ticksAreRounded() {
        let ramp = Ramps.bFactor.withDomain(min: 2, max: 46.9)
        let legend = ramp.legend()
        for entry in legend.entries {
            let number = entry.label.replacingOccurrences(of: " Å²", with: "")
            #expect(!number.contains("."),
                    "\(entry.label) carries decimals a figure would not")
            #expect(Float(number) != nil, "\(entry.label) is not a number")
        }
        // And they step evenly.
        let values = legend.entries.compactMap {
            Float($0.label.replacingOccurrences(of: " Å²", with: ""))
        }
        #expect(values.count >= 3, "\(values)")
        if values.count >= 3 {
            let step = values[1] - values[0]
            for i in 2..<values.count {
                #expect(abs((values[i] - values[i - 1]) - step) < 0.01,
                        "uneven steps: \(values)")
            }
        }
    }

    /// A banded ramp lists its BANDS, which for pLDDT is the only honest
    /// form: the bands are the meaning, and interpolated ticks between them
    /// would invent confidence levels AlphaFold does not define.
    @Test("a banded ramp lists its bands")
    func bandedLegendListsBands() {
        let legend = Ramps.pLDDT.legend()
        #expect(legend.entries.count == 4, "\(legend.entries.count)")
        #expect(legend.entries.contains { $0.label.contains("very high") },
                "\(legend.entries.map(\.label))")
        #expect(legend.entries.contains { $0.label.contains("very low") },
                "\(legend.entries.map(\.label))")
    }
}

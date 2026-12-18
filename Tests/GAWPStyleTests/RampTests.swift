import Testing
import Foundation
// For `DensitySupportCriteria`, so the key's threshold and the selection's
// can be compared rather than both written out as 0.8.
import GAWPData
// For `GrammarVocabulary.properties`, so the refusal's list is checked
// against what the GRAMMAR accepts, not against a second hand-written one.
import GAWPGrammar
@testable import GAWPStyle

@Suite("Ramps")
struct RampTests {

    /// `STYLE.md` §4 rule ①'s substance: a sequential ramp must be monotonic in
    /// perceived lightness, because non-monotonic lightness invents visual
    /// structure that is not in the data. That is the specific charge against
    /// jet, and jet is still PyMOL's `spectrum` default.
    @Test("every sequential ramp is monotonic in lightness, unless convention forbids it")
    func sequentialRampsAreMonotonic() {
        for ramp in Ramps.all where ramp.kind == .sequential {
            if ramp.name == "rainbow" { continue }        // tested below, as the counter-example
            if let convention = ramp.convention, ramp.name == "conservation" {
                // Convention beats aesthetics, per the spec's own opening line.
                // The exemption is recorded in the type, not hidden in a test.
                #expect(convention.contains("ConSurf"))
                continue
            }
            #expect(ramp.isLightnessMonotonic(), "\(ramp.name) is not monotonic")
        }
    }

    /// The counter-example that justifies the rule. If rainbow were monotonic
    /// the rule would be arbitrary.
    @Test("rainbow is NOT monotonic, which is why it is never a default")
    func rainbowIsNotMonotonic() {
        #expect(!Ramps.rainbow.isLightnessMonotonic())
        // It is reachable only by name.
        #expect(Ramps.default(for: "rainbow") != nil)
        #expect(Ramps.default(for: "spectrum") != nil)
        // And it is not the default for any real property.
        for p in ["b-factor", "plddt", "pae", "conservation", "rmsf"] {
            #expect(Ramps.default(for: p)?.name != "rainbow")
        }
    }

    /// `STYLE.md`: pLDDT is "read instantly by everyone; deviating is harmful."
    /// So these must be AlphaFold's colours at AlphaFold's cut points, not a
    /// reinterpretation — the entire value is that a reader already knows them.
    @Test("pLDDT reproduces the AlphaFold bands exactly")
    func plddtBands() {
        let r = Ramps.pLDDT
        #expect(r.kind == .banded)
        #expect(r.bands.count == 4)
        #expect(r.convention?.contains("AlphaFold") == true)

        // The published four colours.
        #expect(r.colour(for: 30).hex == "#FF7D45")      // very low
        #expect(r.colour(for: 60).hex == "#FFDB13")      // low
        #expect(r.colour(for: 80).hex == "#65CBF3")      // confident
        #expect(r.colour(for: 95).hex == "#0053D6")      // very high

        // The cut points are hard edges at 50, 70, 90 — a band, not a gradient.
        #expect(r.colour(for: 49.9).hex == "#FF7D45")
        #expect(r.colour(for: 50.0).hex == "#FFDB13")
        #expect(r.colour(for: 69.9).hex == "#FFDB13")
        #expect(r.colour(for: 70.0).hex == "#65CBF3")
        #expect(r.colour(for: 89.9).hex == "#65CBF3")
        #expect(r.colour(for: 90.0).hex == "#0053D6")
        // 100 belongs to the top band, not off the end.
        #expect(r.colour(for: 100).hex == "#0053D6")
    }

    /// "Asymmetric scaling on signed data lies", because the eye reads distance
    /// from the neutral as magnitude.
    @Test("the charge ramp is symmetric about zero with a neutral centre")
    func chargeIsSymmetric() {
        let r = Ramps.charge(limit: 1)
        #expect(r.kind == .diverging)
        #expect(r.centre == 0)
        #expect(r.domain?.min == -1)
        #expect(r.domain?.max == 1)
        // Zero is the neutral.
        #expect(r.colour(for: 0).hex == "#FFFFFF")
        // Equal magnitudes are equally far from neutral in lightness…
        for m in [Float(0.25), 0.5, 0.75, 1.0] {
            let lo = r.colour(for: -m).measuredLightness
            let hi = r.colour(for: m).measuredLightness
            #expect(abs(lo - hi) < 0.02, "±\(m) differ in lightness: \(lo) vs \(hi)")
        }
        // …and on opposite sides of the hue circle.
        #expect(r.colour(for: -1).H != r.colour(for: 1).H)
        // Rebinding keeps it symmetric.
        let wide = Ramps.charge(limit: 5)
        #expect(wide.domain?.min == -5 && wide.domain?.max == 5)
        #expect(wide.colour(for: 0).hex == "#FFFFFF")
    }

    @Test("values outside the domain clamp rather than wrap or extrapolate")
    func clamping() {
        let r = Ramps.bFactor                 // domain 0–100
        #expect(r.colour(for: -50).hex == r.colour(for: 0).hex)
        #expect(r.colour(for: 500).hex == r.colour(for: 100).hex)
        // A pLDDT of 110 is a bad input; painting it as confident would be
        // worse than clamping it to the top band.
        #expect(Ramps.pLDDT.colour(for: 110).hex == "#0053D6")
        #expect(Ramps.pLDDT.colour(for: -5).hex == "#FF7D45")
    }

    /// Rule ③. Two structures each auto-scaled to their own range are not
    /// comparable, and they get compared constantly, including in print.
    @Test("the domain is explicit, frozen, and rebindable to a shared scale")
    func frozenDomain() {
        let r = Ramps.PAE
        #expect(r.frozenRange == "range 0–30 Å")

        // `colour the predictions by PAE from 0 to 30`
        let rebound = r.withDomain(min: 0, max: 15)
        #expect(rebound.frozenRange == "range 0–15 Å")
        #expect(rebound.units == "Å")
        #expect(rebound.convention == r.convention)
        // The same value reads differently on the two scales, which is exactly
        // why the range has to be stated.
        #expect(r.colour(for: 10).hex != rebound.colour(for: 10).hex)

        // Two structures forced onto one scale agree.
        let a = r.withDomain(min: 0, max: 30)
        let b = r.withDomain(min: 0, max: 30)
        #expect(a.colour(for: 12).hex == b.colour(for: 12).hex)
    }

    /// Rule ②. "PyMOL colours by B-factor and says nothing about the scale."
    @Test("every ramp produces a legend, and continuous ones state their range")
    func legends() {
        for ramp in Ramps.all {
            let l = ramp.legend()
            #expect(!l.title.isEmpty, "\(ramp.name) legend has no title")
            #expect(!l.entries.isEmpty, "\(ramp.name) legend has no entries")
            if ramp.kind == .sequential || ramp.kind == .diverging {
                #expect(l.note?.contains("range") == true,
                        "\(ramp.name) legend omits its range")
            }
        }
        // A banded legend names its bands, because the bands are the meaning.
        let p = Ramps.pLDDT.legend()
        #expect(p.entries.count == 4)
        #expect(p.entries.map(\.label).contains { $0.contains("very high") })
        #expect(p.entries.map(\.label).contains { $0.contains("< 50") })
        // A continuous legend's ticks span the domain.
        let b = Ramps.bFactor.legend(ticks: 5)
        #expect(b.entries.count == 5)
        #expect(b.entries.first?.label == "0 Å²")
        #expect(b.entries.last?.label == "100 Å²")
    }

    /// **THE REFUSAL NAMED SIX OF THIRTEEN, 2026-12-18.**
    ///
    /// `SceneError.unknownRamp` is what anyone typing `colour the protein by
    /// bananas` is told, and it carried a hand-written list: "pick a
    /// property with a convention (pLDDT, PAE, B-factor, conservation,
    /// charge, RMSF)". `Ramps.default(for:)` answered thirteen. Occupancy,
    /// chain, secondary structure and rainbow had been absent from that
    /// sentence since the day each was added, and depth, flexibility, RSCC
    /// and RMSD joined them within hours of starting to draw.
    ///
    /// **Advice that names half the answers reads as though the other half
    /// do not exist.** The message reads `conventionalProperties` now, and
    /// this is the test that the list and the lookup cannot part company:
    /// every name in the list must resolve to a ramp, and every property
    /// the lookup knows must be in the list.
    @Test("the refusal names every ramp, and only ramps")
    func theRefusalNamesEveryRamp() {
        for name in Ramps.conventionalProperties {
            #expect(Ramps.default(for: name) != nil,
                    "the refusal offers `\(name)` and `Ramps.default` has no ramp for it, so following GAWP's own advice gives the same refusal again")
        }
        // The other direction, which is the one that went stale: a property
        // the lookup knows and the sentence does not.
        let advertised = Set(Ramps.conventionalProperties.map { $0.lowercased() })
        for property in GrammarVocabulary.properties.map({ $0.lowercased() })
        where Ramps.default(for: property) != nil {
            #expect(advertised.contains(property),
                    "`colour by \(property)` draws, and the refusal that lists what draws does not mention it")
        }
    }

    /// **A KEY WITH TWO ENTRIES ON A NINE-COLOUR FIGURE, 2026-12-18.**
    ///
    /// `legends()` above asks only that the entries are not EMPTY, which is
    /// the assertion that lets this through: RSCC's key came out as "0" and
    /// "1" under a figure with nine distinct colours in it, because the
    /// decimal places were computed with `Int(-log10(step))` — truncation —
    /// and every tick of a 0…1 ramp rounded to a whole number. Not empty,
    /// and useless.
    ///
    /// A ramp with a FRACTIONAL step must label its ticks with enough
    /// places to tell them apart. That is the property, and it is checked
    /// on every ramp rather than on RSCC, because the next 0…1 quantity
    /// would otherwise repeat it.
    @Test("a continuous legend's ticks are distinguishable, whatever the domain")
    func legendTicksAreDistinct() {
        for ramp in Ramps.all
        where ramp.kind == .sequential || ramp.kind == .diverging {
            guard ramp.domain != nil else { continue }
            let l = ramp.legend(ticks: 5)
            let labels = l.entries.map(\.label)
            #expect(Set(labels).count == labels.count,
                    "\(ramp.name)'s key repeats a label: \(labels)")
            #expect(labels.count >= 4,
                    "\(ramp.name)'s key has \(labels.count) entries — \(labels) — which is not enough to read a continuous ramp by")
        }
    }

    /// **THE HARD LINE `STYLE.md` §4 SPECIFIES, in the right place.**
    ///
    /// The table's RSCC row reads "sequential with a hard threshold
    /// marker", and nothing could express the second half until today. The
    /// marker must appear, must carry its own value, and must sit BETWEEN
    /// the ticks it falls between — it sorted to the bottom of the key on
    /// the first figure, because the two surviving tick values were 0 and
    /// 0.75 and neither is above 0.8.
    @Test("the RSCC key marks the 0.8 line, in order")
    func thresholdMarkerIsInOrder() throws {
        let l = Ramps.rscc.legend(ticks: 5)
        let labels = l.entries.map(\.label)
        let at = try #require(labels.firstIndex { $0.contains("well supported") },
                              "the RSCC key carries no threshold marker: \(labels)")
        #expect(labels[at].contains("0.8"),
                "the marker reads `\(labels[at])` and does not say where the line is")
        #expect(at > 0 && at < labels.count - 1,
                "the marker is at position \(at) of \(labels.count) in \(labels), so it is not between the ticks it falls between")
        // And it is the same number the selection uses. Two copies of 0.8 is
        // a figure and a selection that can disagree about which residues
        // are good.
        #expect(Ramps.rscc.threshold?.value
                == DensitySupportCriteria().wellSupportedThreshold,
                "the key's line and `select residues well supported by density` are different numbers")
    }

    /// Interpolating in sRGB passes through a desaturated middle — the classic
    /// muddy gradient. OKLCH interpolation keeps the midpoint as colourful as
    /// its ends.
    @Test("interpolation is in OKLCH, so a midpoint does not go muddy")
    func oklchInterpolation() {
        // A two-stop ramp between two saturated colours of equal lightness.
        let r = Ramp(name: "t", kind: .sequential,
                     stops: [RampStop(t: 0, colour: Palette.colour(hue: "blue")!),
                             RampStop(t: 1, colour: Palette.colour(hue: "orange")!)],
                     bands: [], domain: (0, 1), centre: nil, units: nil,
                     convention: nil)
        let mid = r.colour(for: 0.5)
        let ends = [r.colour(for: 0).C, r.colour(for: 1).C]
        // The midpoint keeps most of the chroma rather than collapsing to grey.
        #expect(mid.C > ends.min()! * 0.6, "midpoint chroma \(mid.C) vs ends \(ends)")
        // Lightness is held, since both ends share it.
        #expect(abs(mid.measuredLightness - Palette.Step.base.lightness) < 0.01)
    }

    /// A neutral endpoint has no meaningful hue. White is stored with H = 0,
    /// so blending green's 148° towards it walked through yellow and orange and
    /// turned the AlphaFold PAE ramp's midpoint into a cream. Carrying the
    /// chromatic end's hue and dropping only chroma is the fix.
    @Test("interpolating towards a neutral keeps the hue and drops only chroma")
    func achromaticEndpoint() {
        // **BUILT HERE RATHER THAN TAKEN FROM `Ramps`.** This was written
        // against `Ramps.PAE` when that ramp ended at white, and on
        // 2026-12-10 PAE became green→amber→red at Marc's instruction and
        // stopped having a neutral endpoint at all. The behaviour under
        // test is `interpolate`'s, not any one product ramp's styling, and
        // a test that borrows a ramp for its shape breaks the next time
        // somebody restyles it — which is what happened.
        let toWhite = Ramp(
            name: "green to white", kind: .sequential,
            stops: [
                RampStop(t: 0, colour: Palette.colour(hue: "green",
                                                      step: .dark)!),
                RampStop(t: 0.5, colour: Palette.colour(hue: "green",
                                                        step: .light)!),
                RampStop(t: 1, colour: Palette.white),
            ],
            bands: [], domain: (0, 30), centre: nil, units: "Å",
            convention: nil)
        let mid = toWhite.colour(for: 22.5)
        // Must still be green, not warm. Green sits near 148°; a cream is ~80°.
        #expect(mid.H > 110 && mid.H < 190, "midpoint hue \(mid.H) is not green")
        // And paler than the 15 Å stop but not yet white.
        #expect(mid.measuredLightness > toWhite.colour(for: 15).measuredLightness)
        #expect(mid.C > 0.005, "midpoint lost all chroma")
        #expect(mid.C < toWhite.colour(for: 0).C)

        // The same for the diverging charge ramp either side of white.
        let r = Ramps.charge(limit: 1)
        let warm = r.colour(for: -0.5), cool = r.colour(for: 0.5)
        #expect(warm.H < 60 || warm.H > 330, "negative side should stay red")
        #expect(cool.H > 200 && cool.H < 300, "positive side should stay blue")
    }

    /// A diverging ramp is SUPPOSED to be non-monotonic: dark, through neutral,
    /// to dark is what makes its centre legible. Asking the monotonicity
    /// question of one is a category error, not a defect to report.
    @Test("monotonicity is a claim about sequential ramps only")
    func monotonicityScope() {
        #expect(Ramps.charge().kind == .diverging)
        #expect(Ramps.charge().isLightnessMonotonic())
        #expect(Ramps.categorical.isLightnessMonotonic())
        // The lightness genuinely does rise then fall, which is the point.
        let ls = [Float(-1), -0.5, 0, 0.5, 1].map {
            Ramps.charge().colour(for: $0).measuredLightness
        }
        #expect(ls[2] > ls[0] && ls[2] > ls[4], "the centre should be the lightest")
    }

    @Test("hue interpolation takes the short way round the circle")
    func shortestHuePath() {
        // Pink (355°) to red (27°) must pass through 0°, not through green.
        let r = Ramp(name: "t", kind: .sequential,
                     stops: [RampStop(t: 0, colour: Palette.colour(hue: "pink")!),
                             RampStop(t: 1, colour: Palette.colour(hue: "red")!)],
                     bands: [], domain: (0, 1), centre: nil, units: nil,
                     convention: nil)
        let mid = r.colour(for: 0.5)
        // Midway between 355 and 27 the short way is 11°, not 191°.
        let h = mid.H
        #expect(h < 45 || h > 340, "hue \(h) took the long way round")
    }

    @Test("property defaults follow the STYLE.md table, and absent means absent")
    func defaults() {
        #expect(Ramps.default(for: "pLDDT")?.name == "pLDDT")
        #expect(Ramps.default(for: "PAE")?.name == "PAE")
        #expect(Ramps.default(for: "B-factor")?.name == "B-factor")
        #expect(Ramps.default(for: "conservation")?.name == "conservation")
        #expect(Ramps.default(for: "charge")?.kind == .diverging)
        #expect(Ramps.default(for: "chain")?.kind == .categorical)
        // A property with no convention prompts a choice rather than getting a
        // guess dressed as a default.
        #expect(Ramps.default(for: "iptm") == nil)
        #expect(Ramps.default(for: "something made up") == nil)
    }

    @Test("the categorical set is distinct and has no dominant member")
    func categorical() {
        let r = Ramps.categorical
        #expect(r.kind == .categorical)
        #expect(r.domain == nil, "identity has no domain")
        #expect(r.stops.count == 12)
        #expect(Set(r.stops.map(\.colour.hex)).count == 12)
        let ls = r.stops.map(\.colour.measuredLightness)
        #expect(ls.max()! - ls.min()! < 0.002)
    }
}

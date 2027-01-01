import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

@Suite("colour NOUN by PROPERTY")
struct ColourSchemeTests {

    /// **Eighteen properties parsed, applied, and rendered a uniform grey.**
    ///
    /// `SceneState` tracked only `in COLOUR`, so `colour the protein by chain`
    /// wrote its line, reported an effect, and left nothing for a renderer to
    /// read. The figure came out flat while the script said otherwise — and
    /// the script is the thing anyone checks.
    @Test("the scene records a colour scheme")
    func sceneRecordsScheme() throws {
        var scene = SceneState()
        _ = scene.apply(try Canon.parse("colour the protein by chain"))
        #expect(scene.colourSchemes["the protein"] == "chain",
                "\(scene.colourSchemes)")
        // And the line is still written, as always.
        #expect(scene.script.count == 1)
    }

    /// The two forms are MUTUALLY EXCLUSIVE. Colouring a selection flat must
    /// clear any scheme on it and vice versa, or the renderer has to choose
    /// between two live claims and the script does not say which wins.
    @Test("a flat colour and a scheme replace one another")
    func formsAreExclusive() throws {
        var scene = SceneState()
        _ = scene.apply(try Canon.parse("colour the protein by chain"))
        _ = scene.apply(try Canon.parse("colour the protein in red"))
        #expect(scene.colours["the protein"] == "red")
        #expect(scene.colourSchemes["the protein"] == nil,
                "the scheme survived a flat colour")

        _ = scene.apply(try Canon.parse("colour the protein by element"))
        #expect(scene.colourSchemes["the protein"] == "element")
        #expect(scene.colours["the protein"] == nil,
                "the flat colour survived a scheme")
    }

    /// Chains get distinct colours, in order of appearance rather than
    /// alphabetically: a two-chain complex should get the same two colours
    /// whether its chains are A/B or H/L, because a reader comparing panels
    /// cares that chain 1 is chain 1.
    @Test("by chain gives one colour per chain")
    func byChainIsDistinct() throws {
        let s = try ColourSchemeTests.structure("2rh1")
        let idx = try #require(ColourScheme.indices(for: "chain", in: s))
        #expect(idx.count == s.atomCount)
        let distinct = Set(idx)
        #expect(distinct.count > 1, "every atom got the same colour")
        // Atoms in the same residue must share a colour; a chain boundary
        // never falls inside a residue.
        for i in 1..<min(s.atomCount, 4000)
        where s.atoms.residueIndex[i] == s.atoms.residueIndex[i - 1] {
            #expect(idx[i] == idx[i - 1],
                    "one residue spans two chain colours at atom \(i)")
        }
    }

    /// CPK, which every reader already knows: carbon grey, nitrogen blue,
    /// oxygen red, sulfur yellow.
    ///
    /// **The first version wrote oxygen as `1 + 0`, which is 1 — carbon's
    /// index.** Oxygen and carbon rendered identically and the protein came
    /// out red. The distinct-colour count was in the output all along; looking
    /// at the figure is what caught it, which is why this test counts.
    @Test("by element follows CPK and keeps the elements apart")
    func byElementIsCPK() throws {
        let s = try ColourSchemeTests.structure("2rh1")
        let idx = try #require(ColourScheme.indices(for: "element", in: s))
        var seen: [UInt8: Set<UInt8>] = [:]
        for i in 0..<s.atomCount {
            seen[s.atoms.elementZ[i], default: []].insert(idx[i])
        }
        // Each element maps to exactly one colour...
        for (z, colours) in seen {
            #expect(colours.count == 1, "element \(z) has \(colours.count) colours")
        }
        // ...and carbon, nitrogen, oxygen and sulfur are four different ones.
        let key = [6, 7, 8, 16].compactMap { seen[UInt8($0)]?.first }
        #expect(Set(key).count == key.count,
                "two of C/N/O/S share a colour: \(key)")
        #expect(seen[6]?.first == 0, "carbon is not the default grey")
    }

    /// A ramp over a constant or absent column returns nil rather than
    /// painting everything one colour — which is indistinguishable from the
    /// bug this whole file exists to fix.
    @Test("a flat property is refused, not flattened")
    func constantRampIsRefused() {
        #expect(ColourScheme.ramp([Float](repeating: 30, count: 50),
                                  count: 50) == nil,
                "a constant column produced a ramp")
        #expect(ColourScheme.ramp([1, 2, 3], count: 50) == nil,
                "a short column produced a ramp")
    }

    /// Properties needing data a coordinate file does not carry must report
    /// nil so the front ends can be loud, per R2.
    @Test("unsupported properties are refused")
    func unsupportedAreRefused() throws {
        let s = try ColourSchemeTests.structure("1ubq")
        for p in ["conservation", "pae", "local resolution"] {
            #expect(ColourScheme.indices(for: p, in: s) == nil,
                    "\(p) claimed to be drawable")
            #expect(!ColourScheme.canDraw(p))
        }
        // RMSF IS SUPPORTED NOW, AND STILL REFUSES ON THIS FILE.
        //
        // `canDraw` answers "is this a property GAWP knows", and `indices`
        // answers "can it be drawn for THIS structure" — the two part
        // company for the first time here. 1UBQ has one model, and a
        // fluctuation needs two, so the property is known and the answer is
        // still nil.
        #expect(ColourScheme.canDraw("rmsf"), "rmsf is no longer unknown")
        #expect(ColourScheme.indices(for: "rmsf", in: s) == nil,
                "a single model cannot fluctuate")
        for p in ["chain", "element", "b-factor", "bfactor"] {
            #expect(ColourScheme.canDraw(p), "\(p) should be drawable")
        }
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }
}

@Suite("STYLE.md §4 — perceptual ramps")
struct PerceptualRampTests {

    /// **§4 rule ①: "Never rainbow for a sequential quantity — jet is
    /// perceptually non-monotonic and is *still* PyMOL's `spectrum`
    /// default."**
    ///
    /// The first implementation stepped 1…12 around the hue wheel, which is
    /// exactly jet: red, orange, yellow, lime, green, teal, cyan, blue. The
    /// spec names "sequential, viridis family" for B-factor and the code did
    /// the one thing the spec forbids by name.
    @Test("the sequential ramp rises in lightness, monotonically")
    func sequentialIsMonotonic() throws {
        // **READ FROM THE COLOURS THE FIGURE DRAWS**, which since
        // 2026-12-08 are the ramp's own, sampled into the 64-slot
        // scale block. This walked `sequentialStops` and indexed
        // `Palette.all[Int(index) - 1]`, which is only valid for a
        // hue slot — so it could not survive the change, and could
        // never have measured viridis in the first place: it was
        // measuring the nine palette entries nearest to viridis.
        var previous = -Float.greatestFiniteMagnitude
        var saw = 0
        for c in PaletteSlots.scaleSamples(Ramps.bFactor) {
            let l = OKLab.lightness(sRGB: (c.r, c.g, c.b))
            #expect(l >= previous - 0.02,
                    "lightness fell at sample \(saw): \(l) after \(previous)")
            previous = l
            saw += 1
        }
        #expect(saw == PaletteSlots.rampSteps,
                "\(saw) samples, not \(PaletteSlots.rampSteps)")
    }

    /// It must also SPAN enough lightness to be readable. A ramp that rises
    /// monotonically across a tenth of the range is monotonic and useless.
    @Test("the sequential ramp spans a usable range")
    func sequentialSpans() {
        let block = PaletteSlots.scaleSamples(Ramps.bFactor)
        func lightness(_ c: Colour) -> Float {
            OKLab.lightness(sRGB: (c.r, c.g, c.b))
        }
        let first = lightness(block.first!)
        let last = lightness(block.last!)
        #expect(last - first > 0.4,
                "the ramp spans \(last - first) in lightness")
    }

    /// **§4: charge gets "diverging red–white–blue, symmetric about zero",
    /// because "asymmetric scaling on signed data lies".** A ramp whose
    /// midpoint sits anywhere but zero puts neutral residues in the red or
    /// the blue, which is a claim about the chemistry.
    @Test("the diverging ramp is symmetric about zero")
    func divergingIsSymmetric() throws {
        // Values from -2 to +6: a naive min-max ramp would put zero a
        // quarter of the way up and colour it as negative.
        var values = [Float]()
        for i in 0..<9 { values.append(Float(i) - 2) }
        let out = try #require(ColourScheme.ramp(values, count: values.count,
                                                 diverging: true))
        let zeroIndex = values.firstIndex(of: 0)!
        let plusTwo = values.firstIndex(of: 2)!
        let minusTwo = values.firstIndex(of: -2)!
        // Zero sits at the midpoint of the stop list, so equal and opposite
        // charges are equally far from it.
        // The midpoint of the figure's scale block, which is where
        // `scaleSlot(0.5)` lands — the stop list this used to read is
        // gone, and with it the eight approximations it held.
        let mid = PaletteSlots.scaleSlot(0.5) ?? 0
        // `<= 12` ON A PALETTE INDEX IS NOT AN ASSERTION.
        //
        // `mid` is an index into the stop list, and MEASURED both sides are
        // 9 — exact. A tolerance of 12 accepts indices -3 through 21, which
        // is the whole palette and then some: the claim "zero sits at the
        // midpoint" could not fail however the ramp was built.
        //
        // ±1 so an even/odd change in the stop count cannot fail the suite
        // for a legitimate reason, while a ramp that puts zero anywhere else
        // does.
        #expect(abs(Int(out[zeroIndex]) - Int(mid)) <= 1,
                "zero is not at the midpoint: \(out[zeroIndex]) vs \(mid)")
        #expect(out[plusTwo] != out[minusTwo],
                "+2 and -2 got the same colour")
    }

    /// Charge is the residue-level count a structural biologist does by hand.
    /// `electrostatics` was "honestly undrawable" here until 2026-12-31 and
    /// is a Coulomb potential of those same charges now: `CoulombTests`.
    @Test("charge colours the charged residues and nothing else")
    func chargeIsResidueLevel() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1ubq.cif"))
        let idx = try #require(ColourScheme.indices(for: "charge", in: s))
        #expect(Set(idx).count > 1, "charge produced one colour")
        #expect(ColourScheme.canDraw("charge"))
        // And electrostatics is a different colouring of the same atoms:
        // a potential, which reaches residues that carry no charge.
        let potential = try #require(
            ColourScheme.indices(for: "electrostatics", in: s))
        #expect(potential != idx)
    }
}

@Suite("STYLE.md §4 rule ③ — the frozen range")
struct FrozenRangeTests {

    /// **The `from … to …` tail parsed and was thrown away.**
    ///
    /// The scheme name was taken as everything before " from " and the range
    /// went nowhere, so a script could state a range, a reader could see it in
    /// the script, and the figure auto-scaled anyway. That is worse than not
    /// supporting it: the script says one thing and the image does another.
    ///
    /// §4 rule ③ exists because *"two structures each auto-scaled to their own
    /// range are not comparable — and they get compared constantly, including
    /// in print."*
    @Test("the scene records an explicit range")
    func sceneRecordsRange() throws {
        var scene = SceneState()
        _ = scene.apply(try Canon.parse(
            "colour the protein by b-factor from 10 to 40"))
        #expect(scene.colourSchemes["the protein"] == "B-factor",
                "\(scene.colourSchemes)")
        let range = try #require(scene.colourRanges["the protein"])
        #expect(range == 10...40, "\(range)")

        // Without the tail there is no range, and the scheme is unchanged.
        var auto = SceneState()
        _ = auto.apply(try Canon.parse("colour the protein by b-factor"))
        #expect(auto.colourSchemes["the protein"] == "B-factor")
        #expect(auto.colourRanges["the protein"] == nil,
                "a range appeared from nowhere")
    }

    /// **An explicit range OVERRIDES the data.** A range that quietly widened
    /// to fit an outlier would defeat the entire purpose.
    @Test("the stated range beats the data's own")
    func statedRangeWins() throws {
        // Values 0…100, coloured over 40…60: everything below 40 must share
        // the bottom stop and everything above 60 the top.
        var values = [Float]()
        for i in 0...100 { values.append(Float(i)) }
        let narrow = try #require(ColourScheme.ramp(values,
                                                    count: values.count,
                                                    range: 40...60))
        #expect(narrow[0] == narrow[39],
                "values below the range differ from one another")
        #expect(narrow[61] == narrow[100],
                "values above the range differ from one another")
        #expect(narrow[0] != narrow[100],
                "the two extremes collapsed to one colour")
        // And the full-range version spreads them out instead.
        let wide = try #require(ColourScheme.ramp(values,
                                                  count: values.count))
        #expect(wide[0] != wide[39], "the auto ramp lost its spread")
    }

    /// **A value outside the range crashed the exporter.** The clamp was
    /// written in a comment and applied only to the top, with `min`, so a
    /// B-factor below the stated lower bound produced a NEGATIVE array index
    /// and a Swift trap — exit 133 from a perfectly legal figure script.
    ///
    /// Auto-scaling hid it completely: `t` is in 0…1 by construction when the
    /// range comes from the data, so this could only appear once rule ③ was
    /// honoured.
    @Test("values outside the range clamp instead of crashing")
    func outOfRangeClamps() throws {
        let values: [Float] = [-500, -1, 0, 50, 100, 1e6]
        let out = try #require(ColourScheme.ramp(values, count: values.count,
                                                 range: 0...100))
        #expect(out.count == values.count)
        // **IN THE SCALE BLOCK, not in 1…60.** This read `v >= 1 && v <=
        // 60` — the hue range — which was incidental to the claim and
        // became false when a ramp stopped being approximated by palette
        // hues. What it is about is that nothing lands outside the table:
        // the crash was a NEGATIVE index, and the block is where a ramp's
        // indices legitimately are.
        for v in out {
            #expect(PaletteSlots.scaleSlots.contains(Int(v)),
                    "index \(v) is outside the scale block \(PaletteSlots.scaleSlots)")
        }
        #expect(out[0] == out[1], "the two values far below the range differ")
        #expect(out[4] == out[5], "the two values far above the range differ")
    }

    /// The range is REPORTED, because a freeze nobody can see is a freeze
    /// nobody can check.
    @Test("the renderer says which scale it used")
    func rangeIsReported() throws {
        let src = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent(
                    "Sources/GAWPRender/SceneRenderer.swift"),
            encoding: .utf8)
        #expect(src.contains("[frozen]"),
                "a frozen range is never reported")
        #expect(src.contains("auto-scaled"),
                "an auto-scaled figure does not say so")
    }
}

@Suite("One set of ramps")
struct RampConsolidationTests {

    /// **`Ramps` has existed since Phase 2** — real viridis stops (#440154
    /// through #FDE725), AlphaFold's pLDDT bands, ConSurf conservation, a
    /// symmetric charge ramp, and a `Legend` model — and I built a second set
    /// by hand out of palette indices without opening the file.
    ///
    /// The fifth thing rebuilt in one session that was already there, after
    /// `SceneRenderer`, `SurfaceNets`, `TierScheduler` and
    /// `GPUGeometry.isVisible`.
    /// **ASKED OF THE BEHAVIOUR, NOT OF THE SOURCE.** This grepped
    /// `ColourScheme.swift` for "stops(of: Ramps.bFactor)", which
    /// stopped existing when the nine-sample path did — the fourth
    /// source-reading proxy in two days to fail on a correct change.
    /// What it meant to ask is that every property drawn with a ramp
    /// names which ramp, so the figure's 64 scale slots can hold it.
    @Test("every ramped property names its ramp")
    func schemeUsesRamps() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1ubq.cif"))
        for property in ["b-factor", "occupancy", "charge"] {
            let idx = try #require(
                ColourScheme.indices(for: property, in: s),
                "\(property) drew nothing")
            let ramp = Ramps.default(for: property)
            #expect(ramp != nil, """
                \(property) is drawn with a ramp and names none, so \
                its colours index whichever ramp the last figure \
                left in the scale block
                """)
            // And every index it emitted is IN that block.
            let stray = Set(idx).filter {
                !PaletteSlots.scaleSlots.contains(Int($0))
            }
            #expect(stray.isEmpty, """
                \(property) emitted \(stray.sorted()) outside the \
                scale block, which are palette hues and not points \
                on the ramp
                """)
        }
    }

    /// `Ramps.bFactor` is viridis, and viridis begins at a DARK PURPLE —
    /// #440154. Seeing purple in a B-factor figure is the ramp working, not a
    /// palette-matching failure, which is what I first suspected.
    @Test("viridis begins dark purple and ends pale yellow")
    func viridisEndsAreRight() {
        let ramp = Ramps.bFactor
        let (lo, hi) = ramp.domain ?? (0, 1)
        let low = ramp.colour(for: lo), high = ramp.colour(for: hi)
        // Dark and blue-violet at the bottom.
        #expect(low.b > low.g, "the low end is not blue-violet")
        #expect(OKLab.lightness(sRGB: (low.r, low.g, low.b)) < 0.4,
                "the low end is not dark")
        // Light and yellow at the top.
        #expect(high.r > 0.8 && high.g > 0.8 && high.b < 0.4,
                "the high end is not yellow")
    }

    /// **THE APPROXIMATION IS GONE, and this is what it cost.**
    ///
    /// This test used to assert the lossy step was DOCUMENTED, and
    /// its own comment measured the loss: *"Nine ramp samples
    /// collapse to six distinct palette entries in a 60-colour
    /// palette, and the alternative — a per-figure palette texture —
    /// is worth doing and was not worth doing today."* Marc saw the
    /// six: 1UBQ by B-factor as a surface, banded, with magenta in
    /// the low-B core under a key containing no magenta.
    ///
    /// 2026-12-08 was the day it was worth doing. 56 distinct
    /// colours over 660 atoms, every one of them a point on viridis.
    @Test("the ramp is no longer approximated")
    func rampIsNotApproximated() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1ubq.cif"))
        let idx = try #require(
            ColourScheme.indices(for: "b-factor", in: s))
        let distinct = Set(idx).count
        #expect(distinct > 40, """
            1UBQ by B-factor drew \(distinct) distinct colours over \
            \(idx.count) atoms. Six was the banding Marc reported.
            """)
        // **AND EVERY COLOUR IS ON THE RAMP.** The magenta was a
        // palette hue the nearest-colour search picked; indices in
        // the scale block cannot be one, because the block is the
        // ramp. Asserted rather than assumed: it is the whole claim.
        let block = PaletteSlots.scaleSamples(Ramps.bFactor)
        for i in Set(idx).sorted() {
            let slot = Int(i) - PaletteSlots.scaleBase
            #expect(slot >= 0 && slot < block.count, """
                slot \(i) is outside the scale block, so it is a \
                palette hue and not a point on viridis
                """)
        }
    }

    static func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path),
                          encoding: .utf8)
    }
}

/// **An unknown colouring is not an unavailable one.**
///
/// `colour the protein by unicorn` was answered with "needs data a coordinate
/// file does not carry" — the `default` branch, which treated every
/// unrecognised word as a real property awaiting data. A reader is then sent
/// looking for the file that would supply it, which is the plausible wrong
/// answer R2 forbids.
@Suite("unknown colourings say so")
struct UnknownColouringTests {

    @Test("a word GAWP has never heard of is named as unknown")
    func unknownIsUnknown() {
        let r = MissingInput.reason(for: "unicorn")
        #expect(r.contains("not a colouring GAWP knows"),
                "an unknown colouring was explained as missing data: \(r)")
        #expect(!r.contains("needs data"),
                "an unknown colouring still claims to need data: \(r)")
    }

    /// AND IT SAYS WHAT IS AVAILABLE, because a refusal that does not point
    /// anywhere is a dead end.
    @Test("the refusal lists the colourings that do exist")
    func listsWhatExists() {
        let r = MissingInput.reason(for: "unicorn")
        #expect(r.contains("chain"), "the list omits chain: \(r)")
        #expect(r.contains("B-factor"), "the list omits B-factor: \(r)")
    }

    /// POSITIVE CONTROL: a property that genuinely exists but cannot be
    /// computed keeps its own explanation, which is the useful one.
    @Test("an unavailable property still explains what it needs")
    func unavailableStillExplains() {
        let pae = MissingInput.reason(for: "pae")
        #expect(pae.contains("PAE"), "PAE lost its explanation: \(pae)")
        #expect(!pae.contains("not a colouring GAWP knows"),
                "a real property was called unknown: \(pae)")
        let cons = MissingInput.reason(for: "conservation")
        #expect(cons.contains("alignment"),
                "conservation lost its explanation: \(cons)")
    }

    /// Every drawable colouring is in the list the refusal offers, or the
    /// advice points at something that does not work.
    @Test("the advertised list matches what the renderer draws")
    func listIsHonest() {
        for name in ["chain", "element", "rainbow", "hydrophobicity"] {
            #expect(MissingInput.known.contains(name),
                    "\(name) is drawable but not offered in the list")
        }
    }
}

/// **A NEUTRAL BAND MUST NOT COME BACK GREEN.**
///
/// `PaletteTexture.indices()` appends a block of greys with this note:
/// "A desaturated colour has no near hue, so it landed on green. The figure
/// came out green while the script said light grey, which is worse than the
/// silent no-op it replaced: a wrong answer that looks deliberate."
///
/// The block was added. **The search that produced the defect was not
/// changed to look at it** — `nearestPaletteIndex` walked `Palette.all`,
/// which is the twelve hues and nothing else, so every grey in every scheme
/// still landed on a hue. `colour the protein by hydrophobicity` drew its
/// neutral band pale green under a legend whose swatch is grey, which is a
/// figure contradicting its own key.
@Suite struct GreyLandsOnGrey {

    /// The greys the palette publishes, as `PaletteSlots` lays them out.
    private static func greySlots() -> [UInt8] {
        let base = 1 + Palette.all.count
        return PaletteSlots.greys.indices.map { UInt8(base + $0) }
    }

    /// The colour a slot actually draws.
    ///
    /// `PaletteTexture.indices()` builds this table in GAWPRender, which a
    /// style test cannot import. It is rebuilt here from `PaletteSlots`,
    /// which is the type that OWNS the layout and which that table forwards
    /// to — so this is the same arithmetic, not a second copy of it.
    private static func drawn(_ slot: UInt8) -> Colour {
        var table = [Palette.grey(percent: 80)] + Palette.all.map(\.colour)
        table += PaletteSlots.greys.map { Palette.grey(percent: $0) }
        return Int(slot) < table.count ? table[Int(slot)]
                                       : Palette.grey(percent: 80)
    }

    @Test func aGreyResolvesToAGreySlot() {
        for percent in PaletteSlots.greys {
            let want = Palette.grey(percent: percent)
            let slot = ColourScheme.nearestPaletteIndex(want)
            let greys = Set(Self.greySlots() + [0])
            let drawn = Self.drawn(slot)
            // A hue has chroma; a grey has none. The channels of the colour
            // actually drawn are what a reader sees, so they are what this
            // measures rather than the slot number alone.
            let spread = max(drawn.r, max(drawn.g, drawn.b))
                - min(drawn.r, min(drawn.g, drawn.b))
            let near = "grey \(Int(percent))% resolved to slot \(slot), which "
                + "draws r\(drawn.r) g\(drawn.g) b\(drawn.b) — a spread of "
                + "\(spread), so the figure shows a hue where the script and "
                + "the legend both say grey"
            #expect(spread < 0.04, "\(near)")
            #expect(greys.contains(slot), "\(near)")
        }
    }

    /// The band Marc met: hydrophobicity's middle category.
    @Test func hydrophobicityNeutralIsNotGreen() {
        let slot = ColourScheme.nearestPaletteIndex(Palette.grey(percent: 80))
        let drawn = Self.drawn(slot)
        let green = drawn.g > drawn.r + 0.02 && drawn.g > drawn.b + 0.02
        let said = "the neutral band of `colour the protein by "
            + "hydrophobicity` draws r\(drawn.r) g\(drawn.g) b\(drawn.b) "
            + "from slot \(slot), under a legend whose swatch is grey"
        #expect(!green, "\(said)")
    }
}

/// **A FLAT COLUMN IS NOT AN UNKNOWN PROPERTY.**
///
/// `colour the protein by occupancy` on 1ATP answered "is not a
/// colouring GAWP knows. Try: chain, element, B-factor, occupancy, …" —
/// a rejection whose own suggestion list named the thing it rejected.
/// Occupancy was implemented all along; every atom in 1ATP has
/// occupancy 1.00, so the ramp's `guard hi > lo` returned nil and nil
/// read as "unknown".
@Suite("a uniform column is reported as uniform, not unknown")
struct FlatColumnReasonTests {

    private func load(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    @Test("a uniform occupancy column says so, and does not blame v1")
    func uniformSaysSo() throws {
        let crn = try load("1crn")
        let n = MissingInput.note(for: "occupancy", in: crn)
        #expect(n.reason.contains("every atom"), "said: \(n.reason)")
        // **THE PREFIX IS A CLAIM TOO.** "in v1" sends the reader to
        // wait for a release that will not change anything.
        #expect(n.prefix == "NOT DRAWN", "prefix said: \(n.prefix)")
    }

    /// **THE CONTROL.** A genuinely unknown word must still get the
    /// list, or the fix above has simply swallowed every refusal.
    @Test("an unknown property still gets the list")
    func unknownStillListed() throws {
        let crn = try load("1crn")
        let n = MissingInput.note(for: "unicorn", in: crn)
        #expect(n.reason.contains("not a colouring"), "said: \(n.reason)")
        #expect(n.prefix == "NOT DRAWN in v1", "prefix said: \(n.prefix)")
    }

    /// **AND THE OTHER CONTROL: it works where there is a range.** A
    /// message fix that quietly left the feature broken would pass both
    /// tests above.
    @Test("occupancy ramps where the column varies")
    func varyingRamps() throws {
        let ejg = try load("1ejg")
        let idx = ColourScheme.indices(for: "occupancy", in: ejg)
        #expect(idx != nil, "1EJG has alternate conformers and did not ramp")
        #expect(Set(idx ?? []).count > 1, "ramped to a single colour")
        #expect(ColourScheme.constantColumn("occupancy", in: ejg) == nil,
                "1EJG's occupancy was read as uniform")
    }
}

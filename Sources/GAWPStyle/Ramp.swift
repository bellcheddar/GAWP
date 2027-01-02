// Ramps and legends (`STYLE.md` §4). Task 2.10.
//
// Three rules from the spec, each of which is a correctness property rather
// than a preference:
//
//  ① Sequential for magnitude, diverging for signed, categorical for identity.
//    Never rainbow for a sequential quantity — jet is perceptually
//    non-monotonic, so it invents structure that is not in the data, and it is
//    still PyMOL's `spectrum` default.
//  ② Always emit a legend. A property-coloured figure without a scale is
//    uninterpretable.
//  ③ Normalisation is explicit and frozen. Two structures each auto-scaled to
//    their own range are not comparable, and they get compared constantly —
//    including in print.
//
// Rule ③ is why `Ramp` carries its domain rather than taking one per call: a
// ramp with a floating domain cannot be frozen, and an unfrozen domain is the
// error this design exists to prevent.

import Foundation
// For `DensitySupportCriteria.wellSupportedThreshold`, so the hard line the
// RSCC key draws and the line `select residues well supported by density`
// draws are ONE number. Two copies of 0.8 is a figure and a selection that
// can disagree about which residues are good.
import GAWPData

public enum RampKind: String, Sendable, Equatable {
    /// Magnitude: one direction, perceptually monotonic.
    case sequential
    /// Signed data about a meaningful zero.
    case diverging
    /// Identity, not magnitude.
    case categorical
    /// Fixed bands with hard edges, where the convention IS the meaning.
    case banded
}

/// A stop on a continuous ramp: a position in [0,1] and a colour.
public struct RampStop: Sendable, Equatable {
    public let t: Float
    public let colour: Colour
    public init(t: Float, colour: Colour) { self.t = t; self.colour = colour }
}

/// A band on a banded ramp: a half-open value interval and its colour.
public struct RampBand: Sendable, Equatable {
    public let lower: Float
    public let upper: Float
    public let colour: Colour
    public let label: String
}

public struct Ramp: Sendable, Equatable {
    public let name: String
    public let kind: RampKind
    public let stops: [RampStop]
    /// Only for `.banded`.
    public let bands: [RampBand]
    /// The frozen domain. Nil only for a categorical ramp, which has no domain.
    public let domain: (min: Float, max: Float)?
    /// Where the neutral sits, for a diverging ramp. Always zero in practice,
    /// because a diverging ramp about a non-zero centre is a sequential ramp
    /// wearing a disguise.
    public let centre: Float?
    public let units: String?
    /// Names an external convention this ramp reproduces, when it does.
    ///
    /// This exists because `STYLE.md` §4 opens with "domain convention beats
    /// aesthetics", and the two genuinely conflict. ConSurf's conservation
    /// scale runs cyan → white → maroon, which is NOT monotonic in perceived
    /// lightness and so breaks rule ①'s preference for a sequential ramp. It is
    /// kept anyway, because a conservation figure that does not look like every
    /// other conservation figure is worse than one that is perceptually
    /// imperfect. Recording WHICH convention makes that a stated decision
    /// rather than an oversight, and lets the test suite hold every other
    /// sequential ramp to the monotonicity rule.
    public let convention: String?

    /// **A HARD LINE ON THE SCALE, where the field draws one.**
    ///
    /// `STYLE.md` §4's table specifies the RSCC default as *"sequential with
    /// a hard threshold marker"*, and until 2026-12-18 nothing here could
    /// express the second half. The marker matters because RSCC is read
    /// against a convention rather than by eye: 0.8 is the line a validation
    /// report draws, and a continuous ramp with no mark on it asks a reader
    /// to estimate where 0.8 fell — which is the question the figure was
    /// made to answer.
    ///
    /// A `var` with a default, so the ramps that have no threshold are
    /// unchanged and the memberwise initialiser still takes them.
    public var threshold: (value: Float, label: String)?

    /// **THE PROPERTY A ROW OF THIS KEY SELECTS ON, SPELLED THE WAY THE
    /// GRAMMAR SPELLS IT — 2026-12-25.**
    ///
    /// Marc: *"make sure all buttons above the ruler and their resulting
    /// legends produce a legend item that is selectable, for example
    /// b-factor by range"*. A continuous key's rows are TICKS, so a row
    /// means the band from this tick to the next, and the sentence for a
    /// band is `with <property> between <lo> and <hi>` -- which had to be
    /// added to the language first, because it parsed and then selected
    /// the whole structure.
    ///
    /// **Optional, and nil is the honest answer for most ramps.** PAE is
    /// a matrix between residue PAIRS, not a per-residue value, so no
    /// `select` sentence names it; conservation and depth are not loaded
    /// by any path that also draws this key. A ramp with no property here
    /// produces rows with no gesture rather than rows that write a
    /// sentence GAWP will refuse.
    public var selectProperty: String? = nil

    /// A copy of this ramp that knows which property its rows select on.
    /// Written as a method so the shipped ramps stay `let` declarations
    /// with their arguments unchanged -- adding a parameter to the
    /// initialiser would have touched every one of them, including the
    /// four for which the answer is nil.
    public func selecting(_ property: String) -> Ramp {
        var copy = self
        copy.selectProperty = property
        return copy
    }

    public static func == (a: Ramp, b: Ramp) -> Bool {
        a.name == b.name && a.kind == b.kind && a.stops == b.stops
            && a.bands == b.bands && a.domain?.min == b.domain?.min
            && a.domain?.max == b.domain?.max && a.centre == b.centre
            && a.units == b.units && a.convention == b.convention
            && a.threshold?.value == b.threshold?.value
            && a.threshold?.label == b.threshold?.label
    }

    /// Colour for a value. Values outside the domain clamp to the end stops
    /// rather than wrapping or extrapolating — a pLDDT of 110 is a bad input,
    /// and painting it as if it were confident would be worse than clamping.
    public func colour(for value: Float) -> Colour {
        if kind == .banded {
            for b in bands where value >= b.lower && value < b.upper { return b.colour }
            // Above the last band's upper edge belongs to the last band.
            if let last = bands.last, value >= last.upper { return last.colour }
            return bands.first?.colour ?? Palette.grey(percent: 50)
        }
        guard let d = domain, d.max > d.min else {
            return stops.first?.colour ?? Palette.grey(percent: 50)
        }
        var t = (value - d.min) / (d.max - d.min)
        t = max(0, min(1, t))
        return interpolate(t)
    }

    /// Interpolates in OKLCH, not sRGB.
    ///
    /// Mixing two colours by averaging their sRGB channels passes through a
    /// grey, desaturated middle — the classic muddy gradient. Interpolating
    /// lightness, chroma and hue separately keeps the midpoint as colourful as
    /// its ends, and keeps lightness monotonic, which is what makes a
    /// sequential ramp readable.
    func interpolate(_ t: Float) -> Colour {
        guard !stops.isEmpty else { return Palette.grey(percent: 50) }
        if stops.count == 1 || t <= stops[0].t { return stops[0].colour }
        if t >= stops[stops.count - 1].t { return stops[stops.count - 1].colour }
        var i = 0
        while i + 1 < stops.count && stops[i + 1].t < t { i += 1 }
        let a = stops[i], b = stops[i + 1]
        let span = b.t - a.t
        let u = span > 0 ? (t - a.t) / span : 0
        let L = a.colour.L + (b.colour.L - a.colour.L) * u
        let C = a.colour.C + (b.colour.C - a.colour.C) * u
        // An achromatic endpoint has no meaningful hue, so its nominal hue
        // must not be interpolated towards. White is stored with H = 0, and
        // blending green's 148° towards it walks through yellow and orange —
        // which turned the AlphaFold PAE ramp's midpoint into a cream rather
        // than a pale green. When one end is neutral, the other end's hue is
        // carried and only chroma falls.
        let achromatic: Float = 0.01
        var H: Float
        if a.colour.C < achromatic, b.colour.C < achromatic {
            H = a.colour.H
        } else if a.colour.C < achromatic {
            H = b.colour.H
        } else if b.colour.C < achromatic {
            H = a.colour.H
        } else {
            // Hue takes the short way round the circle, or a red-to-pink ramp
            // would travel the long way through green.
            var dh = b.colour.H - a.colour.H
            if dh > 180 { dh -= 360 }
            if dh < -180 { dh += 360 }
            H = a.colour.H + dh * u
        }
        if H < 0 { H += 360 }
        if H >= 360 { H -= 360 }
        return OKLab.resolve(L: L, C: C, H: H)
    }

    /// The frozen record line (`STYLE.md` §4 rule ③).
    public var frozenRange: String {
        guard let d = domain else { return "categorical, no range" }
        let u = units.map { " \($0)" } ?? ""
        // **FOUR SIGNIFICANT FIGURES, since 2026-12-18.** `%g` defaults to
        // six, which was invisible while every domain was a declared round
        // number and showed itself the moment an auto-scaled one reached a
        // figure: `colour the protein by depth` on 1UBQ printed *range
        // 0–5.70519 Å* under the key. A caption carrying five decimals of a
        // quantity measured to about one is false precision, which is a
        // claim like any other. Found by LOOKING at the figure — the
        // colouring, the legend entries and the test all agreed, and the
        // caption was still wrong.
        return String(format: "range %.4g–%.4g%@", d.min, d.max, u)
    }

    /// Rebinds the domain, which is how `colour by PAE from 0 to 30` works and
    /// how two structures are forced onto one shared scale.
    ///
    /// **IT CARRIES `selectProperty` ACROSS, and for ten days it did not.**
    ///
    /// Marc, 2026-12-25: *"B-factor and Domains legend does NOT have the
    /// row icons."* The shipped `Ramps.bFactor` says `.selecting("B-factor")`
    /// and `EveryLegendRowTests` asked `Ramps.bFactor.legend()` and found
    /// every row selectable. **The app never draws that ramp.** It rebinds
    /// the domain to the structure's real range first, and this method
    /// built a fresh `Ramp` through the memberwise initialiser, which has
    /// no `selectProperty` parameter — so the legend the user saw had nil
    /// on every row, `live` was false, and no row ever showed an icon.
    ///
    /// A field added after an initialiser is written is dropped silently by
    /// every explicit construction of that type, and the compiler says
    /// nothing because the default makes the call legal. The test was green
    /// the whole time because it measured the CONSTANT and the figure is
    /// drawn from a COPY.
    /// This ramp's range, units and threshold in the colours a script
    /// named, evenly spaced from low to high. Nil for a ramp that is not a
    /// continuous scale: bands and categories are a convention, and their
    /// colours are the meaning.
    public func inColours(_ colours: [Colour], named: [String]) -> Ramp? {
        guard kind == .sequential || kind == .diverging,
              colours.count >= 2 else { return nil }
        let stops = colours.enumerated().map { n, c in
            RampStop(t: Float(n) / Float(colours.count - 1), colour: c)
        }
        var copy = Ramp(name: name, kind: .sequential, stops: stops,
                        bands: [], domain: domain, centre: nil,
                        units: units,
                        convention: named.joined(separator: " to ")
                            + ", as the script names them",
                        threshold: threshold)
        copy.selectProperty = selectProperty
        return copy
    }

    public func withDomain(min lo: Float, max hi: Float) -> Ramp {
        var copy = Ramp(name: name, kind: kind, stops: stops, bands: bands,
                        domain: (lo, hi), centre: centre, units: units,
                        convention: convention, threshold: threshold)
        copy.selectProperty = selectProperty
        return copy
    }

    /// Whether perceived lightness rises or falls monotonically along the ramp.
    ///
    /// `STYLE.md` rule ① wants this of every SEQUENTIAL ramp, and it is what
    /// makes one readable: non-monotonic lightness invents visual structure
    /// that is not in the data, which is the specific charge against jet.
    ///
    /// A diverging ramp is deliberately non-monotonic — dark, through neutral,
    /// to dark is what makes its centre legible — so asking this of one is a
    /// category error and it answers true rather than reporting a defect.
    public func isLightnessMonotonic(samples: Int = 33) -> Bool {
        guard kind == .sequential else { return true }
        guard let d = domain else { return true }
        let ls = (0..<samples).map { k -> Float in
            let v = d.min + (d.max - d.min) * Float(k) / Float(samples - 1)
            return colour(for: v).measuredLightness
        }
        let rising = zip(ls, ls.dropFirst()).allSatisfy { $1 >= $0 - 1e-3 }
        let falling = zip(ls, ls.dropFirst()).allSatisfy { $1 <= $0 + 1e-3 }
        return rising || falling
    }
}

/// A legend, auto-generated because `STYLE.md` §4 rule ② requires one.
public struct Legend: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        public let label: String
        public let colour: Colour
        /// **What this row STANDS FOR, as an object phrase the grammar
        /// already takes** — `the glycine-rich loop`, `chain A`.
        ///
        /// Marc, 2026-12-25: *"Let's brainstorm ways to make all legends
        /// (motifs, domains, hydrophobicity, etc etc.) interactive with
        /// structure on the canvas … click a legend to select range on
        /// structure, show residue range"*, and then: *"Decision made,
        /// combine all concepts"*.
        ///
        /// A row could not be clicked because a row was a label and a
        /// colour and nothing else: there was no answer to "what would
        /// clicking this select?". This is that answer, and it is a
        /// SENTENCE FRAGMENT rather than a set of residue indices on
        /// purpose — clicking a row has to produce a statement in the
        /// script, or a figure built by clicking is not reproducible by
        /// reading, which is the one promise the whole language rests on.
        ///
        /// Nil where a row names no selectable thing. A sequential ramp's
        /// tick ("23 Å²") is a VALUE, not a set of atoms, and inventing a
        /// band for it here would be deciding where to cut a continuum in
        /// the layout code.
        public var selection: String?

        public init(label: String, colour: Colour,
                    selection: String? = nil) {
            self.label = label
            self.colour = colour
            self.selection = selection
        }
    }
    public let title: String
    public let entries: [Entry]
    public let note: String?
    /// **Whether the figure needs this legend to be readable.**
    ///
    /// A B-factor ramp does: nobody can read 23 Å² off a colour without a
    /// scale, and §4 rule ② says so outright — "a property-coloured figure
    /// without a scale is uninterpretable". A rainbow down a chain does
    /// not: blue to red along a backbone is the one ramp in structural
    /// biology that needs no key, and the box saying so appeared over every
    /// single-chain figure anyone opened.
    ///
    /// The VIEWPORT honours this and the EXPORT does not, because they have
    /// different readers. The person at the viewport chose the ramp a
    /// second ago and has the script line in the margin beside them; a
    /// reader of a published figure has neither, and §7's provenance
    /// promise is about them.
    public var isSelfEvident: Bool = false

    public var text: String {
        ([title] + entries.map { "  \($0.colour.hex)  \($0.label)" }
         + (note.map { ["  (\($0))"] } ?? [])).joined(separator: "\n")
    }
}

public extension Ramp {
    /// A bound written the way the LEXER reads numbers back.
    ///
    /// `String(Float)` gives `1e-05` for a small step and `20.0` for a
    /// round one; the first does not lex as a number at all and the
    /// second is noise in a sentence a reader sees. Trimmed to at most
    /// three decimals with the trailing zeros removed.
    internal func trim(_ v: Float) -> String {
        var t = String(format: "%.3f", v)
        while t.contains("."), t.hasSuffix("0") { t.removeLast() }
        if t.hasSuffix(".") { t.removeLast() }
        return t.isEmpty ? "0" : t
    }

    /// Builds the legend. Banded ramps list their bands by name, which is the
    /// only honest form for pLDDT: the bands ARE the meaning.
    func legend(ticks: Int = 5) -> Legend {
        switch kind {
        case .banded:
            // **A BAND ALREADY IS A RANGE**, so its row needs no
            // arithmetic: `RampBand` carries `lower` and `upper`, and
            // those are the two numbers the sentence wants. pLDDT's four
            // AlphaFold bins are the case that matters -- *very low*,
            // *low*, *confident*, *very high* -- and until the range
            // filter existed none of them could be said at all.
            return Legend(
                title: name,
                entries: bands.map { band in
                    .init(label: band.label, colour: band.colour,
                          selection: selectProperty.map {
                              "residues with a \($0) between"
                              + " \(trim(band.lower)) and \(trim(band.upper))"
                          })
                },
                note: nil)
        case .categorical:
            return Legend(
                title: name,
                entries: stops.enumerated().map {
                    .init(label: "\($0.offset + 1)", colour: $0.element.colour)
                },
                note: nil)
        case .sequential, .diverging:
            guard let d = domain else {
                return Legend(title: name, entries: [], note: "no range")
            }
            let n = max(2, ticks)
            // SIGNIFICANT FIGURES, not raw interpolation. Dividing a real
            // B-factor range into five gives labels like "13.225 Å²", which
            // no published figure carries — a legend is read at a glance and
            // three decimal places are noise that costs legibility.
            //
            // The step is rounded to one significant figure and the ticks
            // land on multiples of it, so a reader sees 0, 10, 20, 30, 40
            // rather than the exact quintiles of whatever this file holds.
            // A NICE STEP from {1, 2, 2.5, 5} × 10ⁿ, the standard axis-tick
            // set — not one significant figure, which rounded a perfectly
            // readable 25 up to 30 and lost the 100 endpoint of a 0…100 ramp.
            let span = d.max - d.min
            let rawStep = span / Float(n - 1)
            let magnitude = pow(10, (log10(max(rawStep, 1e-6))).rounded(.down))
            let normalised = rawStep / magnitude
            let nice: Float
            switch normalised {
            case ..<1.5:  nice = 1
            case ..<2.25: nice = 2
            case ..<3.5:  nice = 2.5
            case ..<7.5:  nice = 5
            default:      nice = 10
            }
            let step = max(nice * magnitude, 1e-6)
            var entries: [Legend.Entry] = []
            var values: [Float] = []
            var seen = Set<String>()
            for k in 0..<n {
                let v = (d.min / step).rounded(.down) * step + step * Float(k)
                guard v <= d.max + step * 0.5 else { break }
                // **DECIMALS FROM THE STEP'S EXPONENT, not from `Int()` of
                // a logarithm — 2026-12-18.**
                //
                // It read `Int(-log10(step)).magnitude`, which TRUNCATES: a
                // step of 0.25 gives -log10 = 0.602, `Int` makes that 0, and
                // every tick of a 0…1 ramp was rounded to a whole number.
                // The first ramp with a 0…1 domain was RSCC, and its key came
                // out as two entries reading "0" and "1" under a figure with
                // nine distinct colours in it — a legend that cannot be used
                // to read the picture it sits beside, which is §4 rule ②'s
                // whole subject.
                //
                // The step is always `nice × 10ⁿ` with nice ∈ {1, 2, 2.5, 5,
                // 10}, so the places needed are `-n`, plus one more for the
                // only member of that set with a fraction in it.
                // The places are `-n`, plus one for the only member of
                // {1, 2, 2.5, 5, 10} with a fraction in it — and the clamp
                // to zero comes LAST. Clamping first gave `0.0 Å²` and
                // `100.0 Å²` on the B-factor key, where the step is 25 and
                // no decimal is wanted: 2.5 × 10¹ is an integer.
                let exponent = Int(log10(magnitude).rounded())
                let decimals = max(0, -exponent + (nice == 2.5 ? 1 : 0))
                let label = String(format: "%.\(decimals)f%@", v,
                                   units.map { " \($0)" } ?? "")
                // A rounded step can repeat a label at the ends; one entry
                // per value keeps the legend honest about how many levels
                // there are.
                guard seen.insert(label).inserted else { continue }
                entries.append(.init(label: label, colour: colour(for: v)))
                values.append(v)
            }
            // **EACH TICK SELECTS ITS OWN BAND, not everything above it.**
            //
            // Done after the loop because a row's upper edge is the NEXT
            // row's value, which is not known while the row is being
            // made. The last tick has no next, so it takes `above`: the
            // ramp clamps everything beyond the domain to the end stop,
            // so that really is the set drawn in that colour.
            //
            // The hard-threshold marker inserted below gets none. It is a
            // LINE, not a band -- it names where the cut falls, and a
            // reader clicking it would have no way to know which side
            // they were asking for.
            if let prop = selectProperty {
                for k in entries.indices where k < values.count {
                    let lo = values[k]
                    if k + 1 < values.count {
                        entries[k].selection = "residues with a \(prop) "
                            + "between \(trim(lo)) and \(trim(values[k + 1]))"
                    } else {
                        entries[k].selection =
                            "residues with a \(prop) above \(trim(lo))"
                    }
                }
            }
            // **THE HARD LINE, INSERTED IN ORDER**, for the ramps that have
            // one. `STYLE.md` §4 specifies RSCC as "sequential with a hard
            // threshold marker": the number means nothing to a reader
            // without the line the field draws at it, and a continuous bar
            // with no mark asks them to estimate where 0.8 fell.
            //
            // It carries the ramp's own colour AT that value, so the key
            // shows which side of the line each colour is on rather than
            // introducing a colour the figure does not contain.
            if let t = threshold, t.value >= d.min, t.value <= d.max {
                // **THE NUMBER IS PART OF THE LABEL.** "well supported" on
                // its own tells a reader there is a line and not where it
                // is, which is the question the marker exists to answer.
                let at = Legend.Entry(
                    label: String(format: "%g — %@", t.value, t.label),
                    colour: colour(for: t.value))
                let here = values.firstIndex { $0 > t.value } ?? entries.count
                entries.insert(at, at: here)
            }
            return Legend(title: name, entries: entries, note: frozenRange)
        }
    }
}

// MARK: - the shipped ramps

public enum Ramps {

    private static func c(_ hue: String, _ step: Palette.Step = .base) -> Colour {
        Palette.colour(hue: hue, step: step)!
    }

    /// AlphaFold's pLDDT bands. `STYLE.md`: "read instantly by everyone;
    /// deviating is harmful." So these are the AlphaFold colours and the
    /// AlphaFold cut points, not a GAWP reinterpretation of them — the whole
    /// value is that a reader already knows what they mean.
    public static let pLDDT = Ramp(
        name: "pLDDT",
        kind: .banded,
        stops: [],
        bands: [
            RampBand(lower: -.infinity, upper: 50,
                     colour: try! ColourParser.hex("#FF7D45"), label: "< 50  very low"),
            RampBand(lower: 50, upper: 70,
                     colour: try! ColourParser.hex("#FFDB13"), label: "50–70  low"),
            RampBand(lower: 70, upper: 90,
                     colour: try! ColourParser.hex("#65CBF3"), label: "70–90  confident"),
            RampBand(lower: 90, upper: 100,
                     colour: try! ColourParser.hex("#0053D6"), label: "> 90  very high"),
        ],
        domain: (0, 100), centre: nil, units: nil,
        convention: "AlphaFold DB pLDDT bands").selecting("pLDDT")

    /// **PAE: GREEN IS GOOD, RED IS BAD — AND THAT IS A DEPARTURE.**
    ///
    /// Marc, 2026-12-10: *"green=good, red=bad"*. It was AlphaFold's own
    /// green-to-white, and `STYLE.md` §4 opens with "domain convention
    /// beats aesthetics", so this is worth saying plainly rather than
    /// leaving for someone to discover as a bug.
    ///
    /// **WHAT THE DEPARTURE BUYS.** On a white page, and on the glass this
    /// panel is drawn on, AlphaFold's pale end is the BACKGROUND colour: a
    /// region of high error and a region with no data look identical, and
    /// the matrix's most important reading — "these two domains are not
    /// placed relative to each other" — is the one that disappears. Ending
    /// at red makes the uncertain regions the loudest thing in the plot,
    /// which is what they are.
    ///
    /// **WHAT IT COSTS.** A reader arriving from the AlphaFold server sees
    /// a different picture of the same numbers, so the scale bar beside
    /// the plot states the units and the range rather than relying on
    /// recognition. `convention` says what this is NOT, because the field
    /// exists to record exactly this kind of decision.
    ///
    /// Three stops, not two: green straight to red passes through a muddy
    /// olive in OKLCH, and the amber midpoint is also the reading a user
    /// wants — "uncertain, but not hopeless".
    ///
    /// **LIGHTNESS FALLS FROM GOOD TO BAD, 0.68 → 0.55 → 0.40**, because §4
    /// rule ① requires a sequential ramp to be monotonic in perceived
    /// lightness and `sequentialRampsAreMonotonic` enforces it. The first
    /// attempt at this was dark green → yellow → deep red, which is
    /// 0.40 → 0.68 → 0.55: a hump in the middle, and precisely the charge
    /// against jet — non-monotonic lightness invents visual structure that
    /// is not in the data.
    ///
    /// **AND THE SECOND ATTEMPT STARTED TOO LIGHT.** That one ran
    /// 0.82 → 0.68 → 0.55, putting the GOOD end at `green light`. Almost
    /// every pair in a confident model is good, so haemoglobin's matrix
    /// came out a pale sage slab — the brightest thing on the glass and
    /// harder to read than the monochrome fade it replaced. Found by
    /// looking at the panel; no assertion distinguishes a legal ramp from
    /// a handsome one, and this one passed every test. Dropping all three
    /// stops a step keeps the order and the hues and gives the panel back
    /// its weight.
    ///
    /// **A CONFIDENT MONOMER WILL STILL LOOK FLAT, AND SHOULD.** Most of
    /// haemoglobin alpha's matrix is under 6 Å, so almost all of it sits in
    /// the first fifth of this scale and reads as one green field. That is
    /// the honest picture: stretching the low end to manufacture contrast
    /// would draw domain structure into a model that does not have any,
    /// which is the same rule being broken from the other direction.
    public static let PAE = Ramp(
        name: "PAE",
        kind: .sequential,
        stops: [
            RampStop(t: 0, colour: c("green", .base)),
            RampStop(t: 0.5, colour: c("orange", .deep)),
            RampStop(t: 1, colour: c("red", .dark)),
        ],
        bands: [], domain: (0, 30), centre: nil, units: "Å",
        convention: "NOT AlphaFold DB's green–white: green good, red bad, "
                  + "by Marc's instruction of 2026-12-10")

    /// B-factor, viridis family: perceptually monotonic and colourblind-safe.
    public static let bFactor = Ramp(
        name: "B-factor",
        kind: .sequential,
        stops: [
            RampStop(t: 0, colour: try! ColourParser.hex("#440154")),
            RampStop(t: 0.25, colour: try! ColourParser.hex("#3B528B")),
            RampStop(t: 0.5, colour: try! ColourParser.hex("#21918C")),
            RampStop(t: 0.75, colour: try! ColourParser.hex("#5EC962")),
            RampStop(t: 1, colour: try! ColourParser.hex("#FDE725")),
        ],
        bands: [], domain: (0, 100), centre: nil, units: "Å²",
        convention: nil).selecting("B-factor")

    /// **OCCUPANCY, which was coloured and had no key.**
    ///
    /// `colour the protein by occupancy` has drawn a figure since
    /// Phase 2 and `Ramps.default(for: "occupancy")` returned nil, so
    /// the legend block skipped it: a continuous scale with nothing to
    /// read it against, which is §4 rule ②'s own complaint. Found on
    /// 2026-12-08 by a test asking that every ramped property name its
    /// ramp, written while giving the figure and the key one source.
    ///
    /// The same stops as `bFactor` — it IS the scale occupancy was
    /// being drawn on — with the domain and units occupancy actually
    /// has: a fraction from 0 to 1, not 0 to 100 Å².
    public static let occupancy = Ramp(
        name: "occupancy",
        kind: .sequential,
        stops: bFactor.stops,
        bands: [], domain: (0, 1), centre: nil, units: nil,
        convention: nil).selecting("occupancy")

    /// ConSurf's nine bins, maroon (conserved) to cyan (variable).
    public static let conservation = Ramp(
        name: "conservation",
        kind: .sequential,
        stops: [
            RampStop(t: 0, colour: try! ColourParser.hex("#10C8D1")),
            RampStop(t: 0.5, colour: Palette.white),
            RampStop(t: 1, colour: try! ColourParser.hex("#A02560")),
        ],
        bands: [], domain: (1, 9), centre: nil, units: nil,
        convention: "ConSurf 9-bin")

    /// Charge. Diverging and SYMMETRIC about zero: `STYLE.md` is explicit that
    /// asymmetric scaling on signed data lies, because the eye reads distance
    /// from the neutral as magnitude.
    public static func charge(limit: Float = 1) -> Ramp {
        let m = abs(limit) == 0 ? 1 : abs(limit)
        return Ramp(
            name: "charge",
            kind: .diverging,
            stops: [
                RampStop(t: 0, colour: c("red", .deep)),
                RampStop(t: 0.5, colour: Palette.white),
                RampStop(t: 1, colour: c("blue", .deep)),
            ],
            bands: [], domain: (-m, m), centre: 0, units: "e",
            convention: nil)
    }

    /// **THE COULOMB POTENTIAL, and its key says it is one.** The words
    /// “electrostatics” alone would let a reader take this for a
    /// Poisson–Boltzmann surface; `Coulomb.swift` has what it is.
    public static let coulomb = Ramp(
        name: "Coulomb potential",
        kind: .diverging,
        stops: charge().stops,
        bands: [], domain: (-Coulomb.limit, Coulomb.limit), centre: 0,
        units: "kcal/(mol·e)",
        convention: "formal charges, ε = 4d, 1.4 Å above each atom")

    public static let rmsf = Ramp(
        name: "RMSF",
        kind: .sequential,
        stops: [
            RampStop(t: 0, colour: c("indigo", .dark)),
            RampStop(t: 0.5, colour: c("teal")),
            RampStop(t: 1, colour: c("yellow", .light)),
        ],
        bands: [], domain: (0, 5), centre: nil, units: "Å",
        convention: nil)

    /// **BURIAL DEPTH, IN ÅNGSTRÖMS — 2026-12-18.**
    ///
    /// The same stops as RMSF, because it is the same KIND of quantity: a
    /// distance, sequential, with a meaningful zero at the surface. The
    /// domain is 0…15 Å, which covers the core of anything short of a
    /// capsid, and `ColourScheme.effectiveRange` replaces it with the
    /// figure's own span so the key never claims a range the picture does
    /// not have.
    ///
    /// **THE NAME CARRIES THE METHOD.** A legend reading `depth (Å)` would
    /// invite a reader to compare it against a published residue-depth
    /// table, and GAWP measures to the nearest exposed ATOM rather than to
    /// the nearest bulk WATER — the same quantity ranked the same way, about
    /// a water radius apart in absolute value. See `BurialDepth`.
    public static let depth = Ramp(
        name: "depth to surface",
        kind: .sequential,
        stops: rmsf.stops,
        bands: [], domain: (0, 15), centre: nil, units: "Å",
        convention: "distance to the nearest solvent-exposed atom")

    /// **FLEXIBILITY, AND ITS OWN RAMP — 2026-12-18.**
    ///
    /// `Ramps.default(for: "flexibility")` returned `rmsf` before today,
    /// which was harmless while nothing drew flexibility and would not have
    /// been afterwards: that ramp is named `RMSF` and carries Å, and this
    /// quantity is neither. A figure coloured by a packing prediction under
    /// a key titled RMSF in ångströms is §4 rule ②'s own complaint — a
    /// legend lying about its own figure — and the lie would have been
    /// about PROVENANCE, which is the worst kind here: it would claim an
    /// ensemble measurement where there is a single structure.
    /// **AND ITS DOMAIN IS 0…1, because it has no units and no absolute
    /// scale.**
    ///
    /// It carried `domain: nil`, on the argument that contact number has no
    /// natural range and the figure should auto-scale. `legends()` caught
    /// what that costs: a sequential ramp with no domain produces a legend
    /// with NO ENTRIES and the note "no range" — a colour bar a reader
    /// cannot read. And the figure it did draw was worse than empty: the
    /// caption said *range 0–26*, which is a contact count, a number no
    /// reader of a flexibility figure has any use for.
    ///
    /// `Flexibility.perAtom` normalises into 0…1 now, so the quantity is
    /// reported as what it actually is — a RELATIVE ranking within this one
    /// structure — and the legend says so.
    public static let flexibility = Ramp(
        name: "flexibility (predicted)",
        kind: .sequential,
        stops: rmsf.stops,
        bands: [], domain: (0, 1), centre: nil, units: nil,
        convention: "relative within one structure, from contact number")

    /// **RSCC, 0 TO 1, SEQUENTIAL, WITH THE HARD LINE AT 0.8 — because
    /// `STYLE.md` §4's table says exactly that.**
    ///
    /// Its row reads *"density support (RSCC) | sequential with a hard
    /// threshold marker"*, and my first version was red → yellow → green:
    /// the convention validation reports use, and NOT what the spec
    /// specifies for this one. It failed `sequentialRampsAreMonotonic` on
    /// the first run, which is the guard working — and reading the row it
    /// pointed at showed the ramp was also MISSING a feature the spec names,
    /// which no test would have caught because nothing could express it.
    ///
    /// The spec's choice is the better one here anyway, and for a reason
    /// this project cares about: red-against-green is the one pairing eight
    /// per cent of men cannot separate, and GAWP has a colour-vision lens
    /// precisely because a figure that fails for them is a figure that
    /// fails. A validation figure is read for WHERE the bad residues are.
    ///
    /// Domain is the correlation's own 0…1 rather than the figure's span:
    /// a structure whose worst residue is 0.91 must not be painted as
    /// though 0.91 were bad.
    public static let rscc = Ramp(
        name: "RSCC",
        kind: .sequential,
        stops: rmsf.stops,
        bands: [], domain: (0, 1), centre: nil, units: nil,
        convention: "real-space correlation, 1 is perfect agreement",
        threshold: (DensitySupportCriteria().wellSupportedThreshold,
                    "well supported"))

    /// **PER-RESIDUE RMSD AFTER AN ALIGNMENT, IN ÅNGSTRÖMS.** The same
    /// stops as RMSF for the same reason as `depth`: a sequential distance
    /// with a meaningful zero.
    public static let rmsd = Ramp(
        name: "RMSD",
        kind: .sequential,
        stops: rmsf.stops,
        bands: [], domain: (0, 5), centre: nil, units: "Å",
        convention: "deviation from the aligned structure")

    /// Categorical, for chains and secondary structure: identity rather than
    /// magnitude. Drawn from the base step so no member dominates — which is
    /// the property the OKLCH palette was built to provide.
    public static let categorical = Ramp(
        name: "chain",
        kind: .categorical,
        stops: ["blue", "orange", "green", "magenta", "teal", "red",
                "indigo", "lime", "pink", "cyan", "violet", "yellow"]
            .enumerated().map { RampStop(t: Float($0.offset), colour: c($0.element)) },
        bands: [], domain: nil, centre: nil, units: nil,
        convention: nil)

    /// Rainbow, offered only when asked for by name. `STYLE.md` rule ①: never
    /// the default for a sequential quantity, but reviewers sometimes want it.
    ///
    /// These are the saturated sRGB stops PyMOL's `spectrum` actually produces,
    /// NOT the equal-lightness palette. Building it from the palette would give
    /// a constant-lightness hue sweep, which is perceptually better but is not
    /// what someone asking for rainbow is asking for — and it would also hide
    /// the defect that rule ① exists to name. Measured lightness along these
    /// stops runs 0.45 → 0.91 → 0.87 → 0.97 → 0.63: non-monotonic, so the eye
    /// reads bands and reversals that are not in the data.
    public static let rainbow = Ramp(
        name: "rainbow",
        kind: .sequential,
        stops: [
            RampStop(t: 0.00, colour: try! ColourParser.hex("#0000FF")),
            RampStop(t: 0.25, colour: try! ColourParser.hex("#00FFFF")),
            RampStop(t: 0.50, colour: try! ColourParser.hex("#00FF00")),
            RampStop(t: 0.75, colour: try! ColourParser.hex("#FFFF00")),
            RampStop(t: 1.00, colour: try! ColourParser.hex("#FF0000")),
        ],
        bands: [], domain: (0, 1), centre: nil, units: nil,
        convention: "PyMOL spectrum, offered only on request")

    /// The default ramp for a property (`STYLE.md` §4 table). Returning nil
    /// rather than a fallback is deliberate: a property with no convention
    /// should prompt a choice, not get a guess.
    /// **THE PROPERTIES THAT HAVE A CONVENTION, enumerable since
    /// 2026-12-18 because a refusal was reading a hand-written copy of
    /// them.** `SceneError.unknownRamp` told anyone who typed `colour the
    /// protein by bananas` to "pick a property with a convention (pLDDT,
    /// PAE, B-factor, conservation, charge, RMSF)" — six, when this
    /// function knew thirteen. Occupancy, chain, secondary structure and
    /// rainbow had been missing from that sentence since they were added,
    /// and depth, flexibility, RSCC and RMSD joined them the same afternoon
    /// they started drawing. **Advice that names half the answers reads as
    /// though the other half do not exist**, which is worse than no advice:
    /// it sends somebody to ask for a feature that shipped.
    ///
    /// The canonical display spelling, so the message reads as GAWP writes
    /// it. Derived from the switch below rather than beside it, and
    /// `RampTests.theRefusalNamesEveryRamp` holds the two together.
    public static let conventionalProperties: [String] = [
        "pLDDT", "PAE", "B-factor", "occupancy", "conservation", "charge",
        "electrostatics", "RMSF", "flexibility", "depth", "RSCC", "RMSD",
        "chain", "secondary structure", "rainbow",
    ]

    public static func `default`(for property: String) -> Ramp? {
        switch property.lowercased() {
        case "plddt": pLDDT
        case "pae": PAE
        case "b-factor", "bfactor": bFactor
        case "conservation": conservation
        case "charge": charge()
        case "electrostatics": coulomb
        case "rmsf": rmsf
        // **ITS OWN RAMP SINCE 2026-12-18**, and this line is the reason:
        // `flexibility` shared `rmsf` here, so the day it started drawing it
        // would have drawn under a key titled RMSF in ångströms.
        case "flexibility": flexibility
        case "depth": depth
        case "rscc": rscc
        case "rmsd": rmsd
        case "occupancy": occupancy
        case "chain", "secondary structure": categorical
        case "rainbow", "spectrum": rainbow
        default: nil
        }
    }

    public static let all: [Ramp] = [pLDDT, PAE, bFactor, conservation,
                                     charge(), rmsf, occupancy, categorical,
                                     rainbow, depth, flexibility, rscc, rmsd]
}

public extension Legend {
    /// The key a script states (`show the legend with red at -10, white
    /// at 0 and blue at 10`), for `SceneRenderer`: the memberwise
    /// initialiser is this module's, and a stated key is the one legend
    /// made outside it.
    static func stated(_ entries: [Entry]) -> Legend {
        Legend(title: "colour key", entries: entries, note: nil)
    }
}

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

    public static func == (a: Ramp, b: Ramp) -> Bool {
        a.name == b.name && a.kind == b.kind && a.stops == b.stops
            && a.bands == b.bands && a.domain?.min == b.domain?.min
            && a.domain?.max == b.domain?.max && a.centre == b.centre
            && a.units == b.units && a.convention == b.convention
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
        return String(format: "range %g–%g%@", d.min, d.max, u)
    }

    /// Rebinds the domain, which is how `colour by PAE from 0 to 30` works and
    /// how two structures are forced onto one shared scale.
    public func withDomain(min lo: Float, max hi: Float) -> Ramp {
        Ramp(name: name, kind: kind, stops: stops, bands: bands,
             domain: (lo, hi), centre: centre, units: units,
             convention: convention)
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
    /// Builds the legend. Banded ramps list their bands by name, which is the
    /// only honest form for pLDDT: the bands ARE the meaning.
    func legend(ticks: Int = 5) -> Legend {
        switch kind {
        case .banded:
            return Legend(
                title: name,
                entries: bands.map { .init(label: $0.label, colour: $0.colour) },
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
            var seen = Set<String>()
            for k in 0..<n {
                let v = (d.min / step).rounded(.down) * step + step * Float(k)
                guard v <= d.max + step * 0.5 else { break }
                let decimals = step < 1 ? max(0, Int(-log10(step)).magnitude) : 0
                let label = String(format: "%.\(decimals)f%@", v,
                                   units.map { " \($0)" } ?? "")
                // A rounded step can repeat a label at the ends; one entry
                // per value keeps the legend honest about how many levels
                // there are.
                guard seen.insert(label).inserted else { continue }
                entries.append(.init(label: label, colour: colour(for: v)))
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
        convention: "AlphaFold DB pLDDT bands")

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
        convention: nil)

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
        convention: nil)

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
    public static func `default`(for property: String) -> Ramp? {
        switch property.lowercased() {
        case "plddt": pLDDT
        case "pae": PAE
        case "b-factor", "bfactor": bFactor
        case "conservation": conservation
        case "charge", "electrostatics": charge()
        case "rmsf", "flexibility": rmsf
        case "occupancy": occupancy
        case "chain", "secondary structure": categorical
        case "rainbow", "spectrum": rainbow
        default: nil
        }
    }

    public static let all: [Ramp] = [pLDDT, PAE, bFactor, conservation,
                                     charge(), rmsf, occupancy, categorical,
                                     rainbow]
}

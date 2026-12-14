// Colour (`STYLE.md` §1). Task 2.9.
//
// The palette is 12 hues × 5 steps, defined in OKLCH so that at a given step
// every hue has the same perceived lightness. That is the whole point: colour
// six chains and none dominates. In sRGB, "blue" and "yellow" at nominally the
// same brightness differ by a factor of three in perceived lightness, and the
// yellow chain reads as the important one whether or not it is.
//
// The load-bearing detail is gamut mapping. Many OKLCH coordinates at useful
// chroma fall outside sRGB, and the obvious fix — clamp the RGB channels —
// changes lightness, which destroys the property the palette exists for. So
// out-of-gamut colours have their CHROMA reduced until they fit, holding L and
// H fixed. Slightly duller, exactly as light.

import Foundation

/// A resolved colour, linear-light RGB in [0, 1] plus the OKLCH it came from.
///
/// The OKLCH is kept, not recomputed: it is the authoritative definition, and a
/// round trip through 8-bit sRGB loses enough to make a lightness comparison
/// fail on quantisation rather than on substance.
public struct Colour: Sendable, Equatable, Hashable {
    /// sRGB, gamma-encoded, in [0, 1] — what a shader or a UI wants.
    public let r: Float, g: Float, b: Float
    /// The defining OKLCH: lightness [0,1], chroma, hue in degrees.
    public let L: Float, C: Float, H: Float
    /// True when chroma had to be reduced to fit sRGB.
    public let gamutMapped: Bool

    public var hex: String {
        func q(_ v: Float) -> Int { Int((max(0, min(1, v)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", q(r), q(g), q(b))
    }

    /// Perceived lightness, recovered from the stored sRGB. Used by tests to
    /// confirm the promise holds after the whole conversion, not just on paper.
    public var measuredLightness: Float { OKLab.lightness(sRGB: (r, g, b)) }
}

/// OKLab / OKLCH conversions (Björn Ottosson's formulation).
public enum OKLab {

    static func linear(fromSRGB c: Float) -> Float {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    static func sRGB(fromLinear c: Float) -> Float {
        // **IN `Double`, BECAUSE WHITE CAME OUT 254.**
        //
        // `1.055 * pow(1, 1/2.4) - 0.055` is exactly 1. In `Float` it is
        // 0.99999994, because 1.055 and 0.055 are not representable and
        // the subtraction keeps the error. Times 255 that is 254.99998,
        // which rounds to 255 and TRUNCATES to 254 — so the answer
        // depended on which of the two a pipeline happened to do.
        //
        // `Palette.white` is `OKLab.resolve(L: 1, C: 0, H: 0)`, whose
        // linear value is exactly 1, so this was every white in the
        // product. A traced export on a white ground wrote 254 254 254
        // over 64% of the frame while the figure declared 255 255 255 —
        // a figure dropped on a white page with a faint grey box around
        // it. The rasterised export rounded and came out right, which is
        // why the two paths disagreed on a colour neither had changed.
        //
        // Doubling the precision is enough: the error is ~6e-8, and a
        // `Double` carries the subtraction exactly where it matters.
        // Clamping instead would have hidden it anywhere but 1.
        let v = Double(c)
        let e = v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055
        return Float(e)
    }

    /// OKLab -> linear sRGB. May return values outside [0,1]: that is how
    /// out-of-gamut is detected, so it is deliberately not clamped here.
    static func linearRGB(L: Float, a: Float, bb: Float) -> (Float, Float, Float) {
        let l_ = L + 0.3963377774 * a + 0.2158037573 * bb
        let m_ = L - 0.1055613458 * a - 0.0638541728 * bb
        let s_ = L - 0.0894841775 * a - 1.2914855480 * bb
        let l = l_ * l_ * l_, m = m_ * m_ * m_, s = s_ * s_ * s_
        return (+4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
    }

    static func oklab(linearRGB r: Float, _ g: Float, _ b: Float)
        -> (L: Float, a: Float, b: Float) {
        let l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
        let m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
        let s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
        let l_ = cbrtf(l), m_ = cbrtf(m), s_ = cbrtf(s)
        return (0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
                1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
                0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_)
    }

    public static func lightness(sRGB c: (Float, Float, Float)) -> Float {
        oklab(linearRGB: linear(fromSRGB: c.0), linear(fromSRGB: c.1),
              linear(fromSRGB: c.2)).L
    }

    private static func inGamut(_ rgb: (Float, Float, Float), slack: Float = 1e-4) -> Bool {
        let (r, g, b) = rgb
        return r >= -slack && r <= 1 + slack
            && g >= -slack && g <= 1 + slack
            && b >= -slack && b <= 1 + slack
    }

    /// OKLCH -> a `Colour`, reducing chroma if necessary to reach sRGB.
    ///
    /// Chroma is found by bisection rather than by an analytic gamut boundary:
    /// the sRGB gamut in OKLCH is not a simple shape, 24 iterations lands within
    /// a quarter of an 8-bit step, and this runs once per palette entry at
    /// startup rather than per pixel.
    public static func resolve(L: Float, C: Float, H: Float) -> Colour {
        let rad = H * .pi / 180
        func rgb(_ c: Float) -> (Float, Float, Float) {
            linearRGB(L: L, a: c * cos(rad), bb: c * sin(rad))
        }
        var chroma = C
        var mapped = false
        if !inGamut(rgb(C)) {
            mapped = true
            var lo: Float = 0, hi = C
            for _ in 0..<24 {
                let mid = (lo + hi) / 2
                if inGamut(rgb(mid)) { lo = mid } else { hi = mid }
            }
            chroma = lo
        }
        let lin = rgb(chroma)
        func enc(_ v: Float) -> Float { max(0, min(1, sRGB(fromLinear: v))) }
        return Colour(r: enc(lin.0), g: enc(lin.1), b: enc(lin.2),
                      L: L, C: chroma, H: H, gamutMapped: mapped)
    }
}

/// The closed palette of `STYLE.md` §1.
public enum Palette {

    /// Step lightnesses. Every hue at a step shares these exactly, which is the
    /// property the whole file exists to provide.
    public enum Step: String, Sendable, CaseIterable {
        case pale, light, base, deep, dark

        /// OKLab L.
        public var lightness: Float {
            switch self {
            case .pale: 0.93
            case .light: 0.82
            case .base: 0.68
            case .deep: 0.55
            case .dark: 0.40
            }
        }
        /// Requested chroma before gamut mapping. Pale steps are near-neutral;
        /// the base step carries the most colour.
        public var chroma: Float {
            switch self {
            case .pale: 0.045
            case .light: 0.095
            case .base: 0.170
            case .deep: 0.150
            case .dark: 0.110
            }
        }
        /// The base step has no word in the grammar: `blue`, not `base blue`.
        public var word: String? { self == .base ? nil : rawValue }
    }

    /// The 12 hues and their OKLCH hue angles, in the order `STYLE.md` lists
    /// them. Angles are chosen so each name lands on the colour a protein
    /// scientist would point at, and so no two are closer than ~20°.
    public static let hueAngles: [(name: String, angle: Float)] = [
        ("red", 27), ("orange", 55), ("yellow", 97), ("lime", 125),
        ("green", 148), ("teal", 178), ("cyan", 213), ("blue", 258),
        ("indigo", 282), ("violet", 305), ("magenta", 332), ("pink", 355),
    ]

    public static let hues: [String] = hueAngles.map(\.name)

    public static func angle(of hue: String) -> Float? {
        hueAngles.first { $0.name == hue }?.angle
    }

    /// One palette entry.
    public static func colour(hue: String, step: Step = .base) -> Colour? {
        guard let h = angle(of: hue) else { return nil }
        return OKLab.resolve(L: step.lightness, C: step.chroma, H: h)
    }

    /// `grey 80%` — neutral at a stated perceived lightness. Defined on OKLab
    /// L rather than on an sRGB byte, so `grey 50%` really is the midpoint of
    /// perceived lightness, which is what someone asking for mid-grey means.
    public static func grey(percent: Float) -> Colour {
        OKLab.resolve(L: max(0, min(100, percent)) / 100, C: 0, H: 0)
    }

    public static let white = OKLab.resolve(L: 1, C: 0, H: 0)
    public static let black = OKLab.resolve(L: 0, C: 0, H: 0)

    /// Every entry, for the swatch sheet and for tests.
    public static var all: [(name: String, colour: Colour)] {
        var out: [(String, Colour)] = []
        for step in Step.allCases {
            for (name, _) in hueAngles {
                let label = step.word.map { "\($0) \(name)" } ?? name
                out.append((label, colour(hue: name, step: step)!))
            }
        }
        return out
    }
}

public enum ColourError: Error, CustomStringConvertible, Equatable {
    case unknownColour(String)
    case badHex(String)

    public var description: String {
        switch self {
        case .unknownColour(let s):
            "'\(s)' is not a colour GAWP knows. Colours are a hue (red, orange, "
            + "yellow, lime, green, teal, cyan, blue, indigo, violet, magenta, "
            + "pink), optionally with a step (pale, light, deep, dark), or "
            + "grey N%, white, black, or a #RRGGBB hex."
        case .badHex(let s): "'\(s)' is not a #RRGGBB hex colour"
        }
    }
}

public enum ColourParser {

    /// Resolves a canonical colour phrase. Legacy names are the grammar's job
    /// (`Vocab.legacyColours`), so by the time a phrase reaches here it is
    /// already `deep pink` rather than `deepsalmon`.
    public static func parse(_ phrase: String) throws -> Colour {
        let text = phrase.trimmingCharacters(in: .whitespaces).lowercased()
        if text.hasPrefix("#") { return try hex(text) }
        if text == "white" { return Palette.white }
        if text == "black" { return Palette.black }

        let words = text.split(separator: " ").map(String.init)
        if words.first == "grey" || words.first == "gray" {
            guard words.count == 2 else {
                // Bare `grey` is mid-grey, which is what people mean by it.
                return Palette.grey(percent: 50)
            }
            let n = words[1].replacingOccurrences(of: "%", with: "")
            guard let v = Float(n) else { throw ColourError.unknownColour(phrase) }
            return Palette.grey(percent: v)
        }
        // `light grey` — A STEP ON GREY, which §12.2 writes in its own
        // worked example (`colour wild type in light grey`) and which the
        // defaults emit for every single-chain structure.
        //
        // It threw. Grey is not a hue, so the step+hue branch below could
        // never match it, and the only grey the parser accepted was
        // `grey N%`. The commonest colour in a comparison figure was
        // unparseable.
        if words.count == 2, words[1] == "grey" || words[1] == "gray",
           let step = Palette.Step(rawValue: words[0]) {
            // Mapped onto the greys the palette already publishes — 0, 20,
            // 50, 80, 100 — so `light grey` is the same grey everywhere
            // rather than a second opinion about what light means.
            switch step {
            case .pale: return Palette.grey(percent: 90)
            case .light: return Palette.grey(percent: 80)
            case .base: return Palette.grey(percent: 50)
            case .deep: return Palette.grey(percent: 30)
            case .dark: return Palette.grey(percent: 20)
            }
        }
        if words.count == 1, let c = Palette.colour(hue: words[0]) { return c }
        if words.count == 2, let step = Palette.Step(rawValue: words[0]),
           step != .base, let c = Palette.colour(hue: words[1], step: step) {
            return c
        }
        throw ColourError.unknownColour(phrase)
    }

    public static func hex(_ s: String) throws -> Colour {
        var t = s.lowercased()
        if t.hasPrefix("#") { t.removeFirst() }
        // #abc shorthand expands by doubling each digit, as in CSS.
        if t.count == 3 {
            t = t.map { "\($0)\($0)" }.joined()
        }
        guard t.count == 6, let v = UInt32(t, radix: 16) else {
            throw ColourError.badHex(s)
        }
        let r = Float((v >> 16) & 0xFF) / 255
        let g = Float((v >> 8) & 0xFF) / 255
        let b = Float(v & 0xFF) / 255
        // Report the OKLCH an arbitrary hex actually has, so a hand-picked
        // colour can still be compared against the palette on lightness.
        let lab = OKLab.oklab(linearRGB: OKLab.linear(fromSRGB: r),
                              OKLab.linear(fromSRGB: g),
                              OKLab.linear(fromSRGB: b))
        let chroma = (lab.a * lab.a + lab.b * lab.b).squareRoot()
        var hue = atan2(lab.b, lab.a) * 180 / .pi
        if hue < 0 { hue += 360 }
        return Colour(r: r, g: g, b: b, L: lab.L, C: chroma, H: hue,
                      gamutMapped: false)
    }
}


/// WHERE THINGS SIT IN THE 1-D PALETTE TEXTURE.
///
/// The layout is a property of the palette, not of the texture that uploads
/// it, so it lives here beside `Palette`. `GAWPRender.PaletteTexture` reads
/// these to build the texture and `ColourScheme` reads them to emit indices —
/// if either kept its own copy they would drift the first time the layout
/// changed, which is the defect this build has removed from a dozen guards.
///
/// ```
/// 0                    the style's default colour (grey 80%)
/// 1 … Palette.all      the named hues
/// then greys.count     the grey steps ColourParser can produce
/// then rampSteps       a smooth rainbow
/// then rampSteps       THE FIGURE'S OWN CONTINUOUS SCALE
/// ```
///
/// **THE LAST BLOCK IS THE ONLY ONE THAT CHANGES.** Everything above it is
/// the same table in every figure GAWP has ever drawn; those 64 slots hold
/// whichever ramp the current figure is using, written into the texture
/// when the ramp changes. §4 rule ③ allows a figure one continuous scale
/// at a time, so one block is enough by construction — and that is what
/// makes it safe for the legend and the figure to be the same numbers
/// rather than two readings of them.
public enum PaletteSlots {

    /// The slot of one hue at one step, derived from the layout rather than
    /// counted by hand.
    ///
    /// **`chainHue` returned slots 1…12, which are the PALEST step.**
    /// `Palette.all` walks steps on the outside and hues on the inside, and
    /// `.pale` is the first case — so the first twelve entries are twelve
    /// hues at L 0.93, C 0.045. Every `colour by chain` figure GAWP has
    /// produced used the faintest colour in the palette, which against the
    /// white export ground reads as barely-there pastel: 1HHO's two chains
    /// came out pale pink and pale mint on a white page.
    ///
    /// Nothing caught it because the indices were valid, distinct, and twelve
    /// of them — every property a test of "chains get different colours"
    /// would check. The defect was in WHICH twelve.
    ///
    /// Computed here so that no caller counts steps by hand: the layout note
    /// above says the pieces must not keep their own copies, and index
    /// arithmetic at a call site is exactly such a copy.
    public static func hue(_ index: Int,
                           step: Palette.Step = .base) -> UInt8 {
        let hues = Palette.hueAngles.count
        let stepIndex = Palette.Step.allCases.firstIndex(of: step) ?? 0
        // Slot 0 is the style's default colour, so the hues start at 1.
        return UInt8(1 + stepIndex * hues + (index % hues))
    }

    /// The grey steps, in the order their slots follow the hues.
    public static let greys: [Float] = [0, 20, 30, 50, 80, 90, 100]

    /// A BLOCK OF SMOOTH RAINBOW SAMPLES.
    ///
    /// `colour by rainbow` came out as **five bands over 76 residues**:
    /// `byRainbow` snapped each residue to the nearest of the ramp's five
    /// stops and then snapped again into the twelve named hues. PyMOL gives a
    /// continuous spectrum.
    ///
    /// The byte-per-atom index was never the constraint. The texture is 1-D,
    /// the GPU buffer is padded to 256, and **20 slots were used** — so the
    /// ramp gets its own contiguous run, in exactly the pattern the greys
    /// already follow.
    ///
    /// ONLY A CONTINUOUS RAMP BELONGS HERE. `pLDDT` is **banded on purpose**:
    /// its bands mean 89 and 91 say different things about whether to believe
    /// a loop, and interpolating hides exactly that. `chain` is categorical
    /// because it is identity, and `conservation` is ConSurf's nine bins.
    /// Smoothing any of those would be a bug dressed as an improvement.
    public static let rampSteps = 64

    /// First slot of the rainbow block.
    public static var rainbowBase: Int { 1 + Palette.all.count + greys.count }

    /// The slot for a normalised position along the rainbow.
    public static func rainbowSlot(_ t: Float) -> UInt8? {
        guard t.isFinite else { return nil }
        let step = Int((max(0, min(1, t)) * Float(rampSteps - 1)).rounded())
        let slot = rainbowBase + step
        guard slot < 256 else { return nil }
        return UInt8(slot)
    }

    /// Where the figure's own continuous scale begins.
    public static var scaleBase: Int { rainbowBase + rampSteps }

    /// **THE SLOT FOR A NORMALISED VALUE ON THE FIGURE'S SCALE.**
    ///
    /// The alternative, until 2026-12-08, was to sample the ramp nine
    /// times and send each sample through `nearestPaletteIndex` — a
    /// search over twelve hues × five steps plus the greys. Measured
    /// on 1UBQ coloured by B-factor as a surface: **6 distinct colours
    /// over 602 atoms, with magenta patches in the low-B core under a
    /// key containing no magenta.** Nine approximations, several
    /// colliding, one landing on a hue viridis does not contain.
    ///
    /// `ColourScheme.stops` said so itself: *"the alternative is a
    /// per-figure palette texture, which is worth doing and is not
    /// worth doing today."*
    public static func scaleSlot(_ t: Float) -> UInt8? {
        guard t.isFinite else { return nil }
        let step = Int((max(0, min(1, t)) * Float(rampSteps - 1)).rounded())
        let slot = scaleBase + step
        guard slot < 256 else { return nil }
        return UInt8(slot)
    }

    /// Every slot the scale block owns, so a test can read them
    /// without repeating the arithmetic.
    public static var scaleSlots: Range<Int> {
        scaleBase ..< (scaleBase + rampSteps)
    }

    /// **THE COLOURS THE SCALE BLOCK HOLDS FOR ONE RAMP.**
    ///
    /// Sampled across the ramp's OWN domain, so the ends land on its
    /// first and last stop rather than on an assumed 0…1 — the same
    /// correction the rainbow block carries.
    ///
    /// Here and not in `PaletteTexture` because it is colour
    /// arithmetic with no Metal in it, and because the tests that
    /// read it are the palette's own: `GAWPStyleTests` does not
    /// import the renderer, and a copy of this in both is exactly
    /// the drift the layout note above forbids.
    public static func scaleSamples(_ ramp: Ramp) -> [Colour] {
        let d = ramp.domain ?? (min: 0, max: 1)
        return (0..<rampSteps).map { i in
            let t = Float(i) / Float(rampSteps - 1)
            return ramp.colour(for: d.min + (d.max - d.min) * t)
        }
    }
}

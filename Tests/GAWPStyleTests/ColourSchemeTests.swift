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
        for p in ["conservation", "pae", "electrostatics", "rmsf"] {
            #expect(ColourScheme.indices(for: p, in: s) == nil,
                    "\(p) claimed to be drawable")
            #expect(!ColourScheme.canDraw(p))
        }
        for p in ["chain", "element", "b-factor", "bfactor"] {
            #expect(ColourScheme.canDraw(p), "\(p) should be drawable")
        }
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(name).cif"))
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
        var previous = -Float.greatestFiniteMagnitude
        var saw = 0
        for index in ColourScheme.sequentialStops {
            let entry = Palette.all[Int(index) - 1]
            let l = OKLab.lightness(sRGB: (entry.colour.r, entry.colour.g,
                                           entry.colour.b))
            #expect(l >= previous - 0.02,
                    "lightness fell at stop \(index): \(l) after \(previous)")
            previous = l
            saw += 1
        }
        #expect(saw >= 7, "\(saw) stops is too few to read as a ramp")
    }

    /// It must also SPAN enough lightness to be readable. A ramp that rises
    /// monotonically across a tenth of the range is monotonic and useless.
    @Test("the sequential ramp spans a usable range")
    func sequentialSpans() {
        func lightness(_ index: UInt8) -> Float {
            let e = Palette.all[Int(index) - 1]
            return OKLab.lightness(sRGB: (e.colour.r, e.colour.g, e.colour.b))
        }
        let first = lightness(ColourScheme.sequentialStops.first!)
        let last = lightness(ColourScheme.sequentialStops.last!)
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
        let stops = ColourScheme.divergingStops
        let mid = stops[stops.count / 2]
        #expect(abs(Int(out[zeroIndex]) - Int(mid)) <= 12,
                "zero is not near the midpoint: \(out[zeroIndex]) vs \(mid)")
        #expect(out[plusTwo] != out[minusTwo],
                "+2 and -2 got the same colour")
    }

    /// Charge is the residue-level count a structural biologist does by hand,
    /// not a Poisson-Boltzmann solve — `electrostatics` needs data a
    /// coordinate file does not carry and still reports as undrawable.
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
        // And electrostatics remains honestly undrawable.
        #expect(!ColourScheme.canDraw("electrostatics"))
        #expect(ColourScheme.indices(for: "electrostatics", in: s) == nil)
    }
}

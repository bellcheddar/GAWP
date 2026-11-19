import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

@Suite("STYLE.md §5 — defaults on load")
struct LoadDefaultsTests {

    /// **`Defaults.appearance` has mapped chain count and predicted-ness to an
    /// appearance since Phase 2, and nothing called it.** So loading an
    /// AlphaFold model showed a uniform colour — which §5 names directly:
    /// *"A uniform colour invites over-trust, the field's current systemic
    /// problem."*
    @Test("each case gets the appearance §5 specifies")
    func defaultsMatchTheSpec() {
        // Single chain: light grey cartoon.
        let single = Defaults.scriptLines(chainCount: 1, isPredicted: false)
        #expect(single.contains("show the protein as cartoon"), "\(single)")
        #expect(single.contains("colour the protein in light grey"),
                "\(single)")

        // Multiple chains: categorical.
        let many = Defaults.scriptLines(chainCount: 4, isPredicted: false)
        #expect(many.contains("colour the protein by chain"), "\(many)")

        // Predicted: pLDDT, whatever the chain count.
        for n in [1, 4] {
            let predicted = Defaults.scriptLines(chainCount: n,
                                                 isPredicted: true)
            #expect(predicted.contains("colour the protein by pLDDT"),
                    "\(predicted)")
        }
    }

    /// **They are SCRIPT LINES, not hidden state.** §1 is absolute that
    /// nothing changes without a line, and a default applied behind the
    /// script's back would make the figure differ from the script — the one
    /// thing this project cannot allow. Written as lines, a default is
    /// visible, overridable, and part of the record a reviewer receives.
    @Test("every default line is a legal statement")
    func defaultsAreGrammatical() throws {
        for predicted in [true, false] {
            for n in [1, 2, 10] {
                for line in Defaults.scriptLines(chainCount: n,
                                                 isPredicted: predicted) {
                    let parsed = try Canon.parse(line)
                    #expect(parsed.render() == line,
                            "\(line) → \(parsed.render())")
                }
            }
        }
    }

    /// **A grey cannot be named from `Palette.all`.** It holds the twelve
    /// chromatic hues and no greys at all, so a reverse lookup matched §5's
    /// grey to a LIGHT GREEN and emitted that as the default for every
    /// monomer. The spec names the colour; the code says it.
    @Test("the single-chain default is grey, not the nearest hue")
    func greyIsNotApproximated() {
        let lines = Defaults.scriptLines(chainCount: 1, isPredicted: false)
        #expect(lines.contains { $0.contains("grey") }, "\(lines)")
        #expect(!lines.contains { $0.contains("green") }, "\(lines)")
        // And the palette genuinely has no grey to have found.
        #expect(!Palette.all.contains { $0.name.contains("grey") })
    }

    /// pLDDT is BANDED, not a smooth ramp: 89 and 91 mean different things
    /// about whether to believe a loop, and interpolating between them hides
    /// exactly that.
    @Test("pLDDT uses AlphaFold's bands and cut points")
    func plddtIsBanded() throws {
        let ramp = Ramps.pLDDT
        #expect(ramp.kind == .banded)
        #expect(ramp.bands.count == 4, "\(ramp.bands.count) bands")
        // The AlphaFold cut points, which §4 says deviating from is harmful.
        let uppers = ramp.bands.map(\.upper)
        #expect(uppers.contains(50) && uppers.contains(70)
                && uppers.contains(90), "\(uppers)")
        // A value either side of a cut point gets a different colour.
        #expect(ramp.colour(for: 89) != ramp.colour(for: 91),
                "the 90 cut point does not separate")
    }

    /// Predicted-ness is read from `exptl.method`, not guessed.
    ///
    /// The first version inferred it from the B-factor range — 0…100 with
    /// values above 90 — and fired on haemoglobin, a 1983 crystal structure,
    /// because B-factors of 60–100 Å² are ordinary in a flexible loop.
    @Test("the experimental method is read from the file")
    func methodIsRead() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        func method(_ name: String) throws -> ExperimentalMethod {
            try MMCIFReader().read(contentsOf: root
                .appendingPathComponent("fixtures/cif/\(name).cif")).method
        }
        #expect(try method("1hho") == .xray, "haemoglobin is not X-ray")
        #expect(try method("6vxx") == .electronMicroscopy,
                "the spike is not cryo-EM")
        #expect(try method("1d3z") == .nmr, "1D3Z is not NMR")
        // None of them is predicted, which the B-factor heuristic got wrong.
        for name in ["1hho", "6vxx", "1d3z", "1ubq", "1ejg"] {
            #expect(try method(name).isPredicted == false,
                    "\(name) was taken for a prediction")
        }
        // A file stating no experiment is treated as computed: AlphaFold and
        // Boltz carry no exptl block, and a real deposition always does.
        #expect(ExperimentalMethod(cif: nil).isPredicted)
    }
}

@Suite("The predicted-model default, without a predicted fixture")
struct PredictedDefaultTests {

    /// **No AlphaFold fixture is committed.** `alphafold.ebi.ac.uk` returns
    /// 403 to this client — with curl's own user-agent as well as GAWP's — so
    /// the network is blocked rather than the client string being at fault.
    ///
    /// Rather than fabricate a file that could be mistaken for a real
    /// prediction, the path is tested where the decision is actually made: a
    /// structure whose `exptl.method` is absent must take the predicted
    /// default. That is exactly what an AlphaFold file looks like — they
    /// carry no `exptl` block at all — and it exercises every line of the
    /// decision without inventing coordinates.
    @Test("a file stating no experiment takes the predicted default")
    func absentMethodIsPredicted() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        var s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1ubq.cif"))
        #expect(s.method == .xray, "the fixture is not X-ray")
        #expect(!s.method.isPredicted)

        // As a predicted file arrives: no exptl block.
        s.method = .unknown
        #expect(s.method.isPredicted,
                "a file stating no experiment is not treated as computed")
        let lines = Defaults.scriptLines(chainCount: 1,
                                         isPredicted: s.method.isPredicted)
        #expect(lines.contains("colour the protein by pLDDT"), "\(lines)")
        // And NOT the grey a monomer would otherwise get: §5's whole point is
        // that a prediction must not open looking like a measurement.
        #expect(!lines.contains { $0.contains("grey") }, "\(lines)")
    }

    /// pLDDT must be drawable, or the default asks for something the renderer
    /// reports as missing — which is worse than no default at all, because
    /// every predicted model would open with a warning.
    @Test("pLDDT is drawable from a B-factor column")
    func plddtIsDrawable() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1ubq.cif"))
        #expect(ColourScheme.canDraw("plddt"))
        let idx = try #require(ColourScheme.indices(for: "pLDDT", in: s))
        #expect(idx.count == s.atomCount)
    }

    /// The bands separate at AlphaFold's cut points, tested on values rather
    /// than on a file: 49/51, 69/71 and 89/91 must each land in different
    /// bands, because those boundaries are what a reader acts on.
    @Test("the band edges fall where AlphaFold puts them")
    func bandEdgesAreExact() throws {
        let pairs: [(Float, Float)] = [(49, 51), (69, 71), (89, 91)]
        for (below, above) in pairs {
            let a = ColourScheme.banded([below], count: 1, ramp: Ramps.pLDDT)
            let b = ColourScheme.banded([above], count: 1, ramp: Ramps.pLDDT)
            let why = "\(below) and \(above) share a band — the cut point "
                    + "between them is not where AlphaFold puts it"
            #expect(a != b, "\(why)")
        }
        // Within a band, two values agree.
        let low = ColourScheme.banded([55], count: 1, ramp: Ramps.pLDDT)
        let alsoLow = ColourScheme.banded([65], count: 1, ramp: Ramps.pLDDT)
        #expect(low == alsoLow, "55 and 65 are both 'low' and must match")
    }
}
